"""
tcc-admin — Lambda do Painel de Operações (TCC Escola Tech, Grupo 2)

Recebe as chamadas do painel /admin/operacoes pelo API Gateway. O API Gateway
já validou o login (token do Cognito) antes de chegar aqui; esta função confere
o GRUPO do usuário em cada chamada:

  - sem grupo (pendente) : só GET /eu
  - operadores           : ver o estado e disparar os testes
  - admins               : tudo acima + aprovar/recusar cadastros (exige MFA)

As ações nas instâncias usam o SSM Run Command (sem SSH, sem porta aberta) e
a permissão da função só alcança instâncias com a tag Name=tcc-web.
Toda chamada é registrada no CloudWatch Logs (quem, quando, o quê).
"""
import json
import os
import re
from datetime import datetime, timedelta, timezone

import boto3

ASG = os.environ["ASG_NAME"]
TG_ARN = os.environ["TG_ARN"]
LB_SUFFIX = os.environ["LB_SUFFIX"]
POOL = os.environ["USER_POOL_ID"]
MAX_MIN = int(os.environ.get("ESTRESSE_MAX_MIN", "10"))
AZS = os.environ.get("AZS", "us-east-1a,us-east-1b").split(",")

asg = boto3.client("autoscaling")
elb = boto3.client("elbv2")
cw = boto3.client("cloudwatch")
ssm = boto3.client("ssm")
idp = boto3.client("cognito-idp")


class Erro(Exception):
    def __init__(self, status, mensagem):
        super().__init__(mensagem)
        self.status = status
        self.mensagem = mensagem


def resposta(status, corpo):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json; charset=utf-8"},
        "body": json.dumps(corpo, default=str, ensure_ascii=False),
    }


# ---------------------------------------------------------------- identidade
def claims_de(evento):
    return evento.get("requestContext", {}).get("authorizer", {}).get("jwt", {}).get("claims", {})


def grupos_de(claims):
    g = claims.get("cognito:groups", "")
    if isinstance(g, list):
        return set(g)
    # o API Gateway entrega como texto: "[admins operadores]"
    return {x for x in re.split(r"[\[\],\s]+", str(g)) if x}


def usuario_tem_mfa(username):
    u = idp.admin_get_user(UserPoolId=POOL, Username=username)
    return "SOFTWARE_TOKEN_MFA" in (u.get("UserMFASettingList") or [])


def exigir_operador(ctx):
    if not ctx["grupos"] & {"admins", "operadores"}:
        raise Erro(403, "Seu cadastro ainda nao foi aprovado.")


def exigir_admin(ctx):
    if "admins" not in ctx["grupos"]:
        raise Erro(403, "Apenas o administrador do painel pode fazer isso.")
    if not usuario_tem_mfa(ctx["username"]):
        raise Erro(403, "Configure o MFA (app autenticador) antes de aprovar cadastros.")


# ---------------------------------------------------------------- AWS: leitura
def grupo_asg():
    return asg.describe_auto_scaling_groups(AutoScalingGroupNames=[ASG])["AutoScalingGroups"][0]


def em_servico(g=None):
    g = g or grupo_asg()
    return [i for i in g["Instances"] if i["LifecycleState"] == "InService"]


def saude_alb():
    r = elb.describe_target_health(TargetGroupArn=TG_ARN)
    return {t["Target"]["Id"]: t["TargetHealth"]["State"] for t in r["TargetHealthDescriptions"]}


def metricas():
    fim = datetime.now(timezone.utc)
    inicio = fim - timedelta(minutes=30)
    r = cw.get_metric_data(
        StartTime=inicio,
        EndTime=fim,
        MetricDataQueries=[
            {
                "Id": "cpu",
                "MetricStat": {
                    "Metric": {"Namespace": "AWS/EC2", "MetricName": "CPUUtilization",
                               "Dimensions": [{"Name": "AutoScalingGroupName", "Value": ASG}]},
                    "Period": 60, "Stat": "Average"},
            },
            {
                "Id": "req",
                "MetricStat": {
                    "Metric": {"Namespace": "AWS/ApplicationELB", "MetricName": "RequestCount",
                               "Dimensions": [{"Name": "LoadBalancer", "Value": LB_SUFFIX}]},
                    "Period": 60, "Stat": "Sum"},
            },
        ],
    )
    saida = {}
    for m in r["MetricDataResults"]:
        pares = sorted(zip(m["Timestamps"], m["Values"]))
        saida[m["Id"]] = [{"t": t.isoformat(), "v": round(v, 1)} for t, v in pares]
    return saida


# ---------------------------------------------------------------- AWS: ações
def rodar(ids, comando, comentario):
    if not ids:
        raise Erro(409, "Nenhuma instancia em servico para receber o comando.")
    r = ssm.send_command(
        InstanceIds=ids,
        DocumentName="AWS-RunShellScript",
        Parameters={"commands": [comando]},
        Comment=comentario[:100],
        TimeoutSeconds=60,
    )
    return r["Command"]["CommandId"]


# ---------------------------------------------------------------- rotas
def rota_eu(ctx, corpo):
    return {
        "nome": ctx["claims"].get("name") or ctx["claims"].get("email"),
        "email": ctx["claims"].get("email"),
        "grupos": sorted(ctx["grupos"]),
        "mfa": usuario_tem_mfa(ctx["username"]),
    }


def rota_estado(ctx, corpo):
    exigir_operador(ctx)
    g = grupo_asg()
    saude = saude_alb()
    instancias = [{
        "id": i["InstanceId"],
        "az": i["AvailabilityZone"],
        "ciclo": i["LifecycleState"],
        "saude_asg": i["HealthStatus"],
        "saude_alb": saude.get(i["InstanceId"], "nao registrada"),
    } for i in g["Instances"]]
    atividades = asg.describe_scaling_activities(AutoScalingGroupName=ASG, MaxRecords=8)["Activities"]
    return {
        "grupo": {"min": g["MinSize"], "max": g["MaxSize"], "desejado": g["DesiredCapacity"]},
        "saudaveis": sum(1 for s in saude.values() if s == "healthy"),
        "instancias": instancias,
        "metricas": metricas(),
        "atividades": [{"inicio": a["StartTime"], "status": a["StatusCode"],
                        "descricao": a["Description"]} for a in atividades],
    }


def rota_estresse(ctx, corpo):
    exigir_operador(ctx)
    minutos = max(1, min(int(corpo.get("minutos", 5)), MAX_MIN))
    seg = minutos * 60
    ids = [i["InstanceId"] for i in em_servico()]
    cmd = ("nohup sh -c 'for i in $(seq $(nproc)); do timeout %d yes > /dev/null & done' "
           "> /dev/null 2>&1 &" % seg)
    cid = rodar(ids, cmd, "painel: estresse %d min por %s" % (minutos, ctx["email"]))
    return {"ok": True, "acao": "estresse", "minutos": minutos, "instancias": ids, "comando": cid}


def rota_derrubar_instancia(ctx, corpo):
    exigir_operador(ctx)
    saude = saude_alb()
    servico = [i["InstanceId"] for i in em_servico()]
    saudaveis = [i for i in servico if saude.get(i) == "healthy"]
    alvo = corpo.get("instancia") or (saudaveis[0] if saudaveis else None)
    if alvo not in servico:
        raise Erro(400, "Instancia invalida ou fora do grupo.")
    if len([i for i in saudaveis if i != alvo]) < 1:
        raise Erro(409, "So ha uma instancia saudavel: derruba-la tiraria o site do ar.")
    cid = rodar([alvo], "systemctl stop nginx", "painel: derrubar %s por %s" % (alvo, ctx["email"]))
    return {"ok": True, "acao": "derrubar-instancia", "instancias": [alvo], "comando": cid}


def rota_derrubar_az(ctx, corpo):
    exigir_operador(ctx)
    az = corpo.get("az")
    if az not in AZS:
        raise Erro(400, "AZ invalida. Use: " + ", ".join(AZS))
    saude = saude_alb()
    servico = em_servico()
    alvos = [i["InstanceId"] for i in servico if i["AvailabilityZone"] == az]
    restantes = [i["InstanceId"] for i in servico
                 if i["AvailabilityZone"] != az and saude.get(i["InstanceId"]) == "healthy"]
    if not alvos:
        raise Erro(409, "Nenhuma instancia em %s." % az)
    if not restantes:
        raise Erro(409, "Nao ha instancia saudavel em outra AZ: o site sairia do ar.")
    cid = rodar(alvos, "systemctl stop nginx", "painel: derrubar AZ %s por %s" % (az, ctx["email"]))
    return {"ok": True, "acao": "derrubar-az", "az": az, "instancias": alvos, "comando": cid}


def rota_restaurar(ctx, corpo):
    exigir_operador(ctx)
    ids = [i["InstanceId"] for i in em_servico()]
    cid = rodar(ids, "pkill -x yes || true; systemctl start nginx", "painel: restaurar por %s" % ctx["email"])
    return {"ok": True, "acao": "restaurar", "instancias": ids, "comando": cid}


def listar_usuarios():
    usuarios = []
    for pagina in idp.get_paginator("list_users").paginate(UserPoolId=POOL):
        for u in pagina["Users"]:
            attrs = {a["Name"]: a["Value"] for a in u.get("Attributes", [])}
            grupos = [g["GroupName"] for g in idp.admin_list_groups_for_user(
                UserPoolId=POOL, Username=u["Username"])["Groups"]]
            usuarios.append({
                "username": u["Username"],
                "nome": attrs.get("name", ""),
                "email": attrs.get("email", ""),
                "status": u["UserStatus"],
                "criado": u["UserCreateDate"],
                "grupos": grupos,
            })
    return usuarios


def rota_cadastros(ctx, corpo):
    exigir_admin(ctx)
    usuarios = listar_usuarios()
    return {
        "pendentes": [u for u in usuarios if not u["grupos"]],
        "aprovados": [u for u in usuarios if u["grupos"]],
    }


def alvo_valido(ctx, corpo):
    username = corpo.get("username", "")
    if not username:
        raise Erro(400, "Informe o usuario.")
    if username == ctx["username"]:
        raise Erro(400, "Voce nao pode alterar o proprio cadastro.")
    grupos = [g["GroupName"] for g in idp.admin_list_groups_for_user(
        UserPoolId=POOL, Username=username)["Groups"]]
    if "admins" in grupos:
        raise Erro(400, "Nao e possivel alterar outro administrador pelo painel.")
    return username, grupos


def rota_aprovar(ctx, corpo):
    exigir_admin(ctx)
    username, _ = alvo_valido(ctx, corpo)
    u = idp.admin_get_user(UserPoolId=POOL, Username=username)
    if u["UserStatus"] != "CONFIRMED":
        raise Erro(409, "O usuario ainda nao confirmou o e-mail.")
    idp.admin_add_user_to_group(UserPoolId=POOL, Username=username, GroupName="operadores")
    return {"ok": True, "acao": "aprovar", "username": username}


def rota_recusar(ctx, corpo):
    """Recusa um pendente ou revoga um operador: em ambos os casos o usuario e apagado."""
    exigir_admin(ctx)
    username, _ = alvo_valido(ctx, corpo)
    idp.admin_delete_user(UserPoolId=POOL, Username=username)
    return {"ok": True, "acao": "recusar", "username": username}


ROTAS = {
    "GET /eu": rota_eu,
    "GET /estado": rota_estado,
    "POST /acoes/estresse": rota_estresse,
    "POST /acoes/derrubar-instancia": rota_derrubar_instancia,
    "POST /acoes/derrubar-az": rota_derrubar_az,
    "POST /acoes/restaurar": rota_restaurar,
    "GET /admin/cadastros": rota_cadastros,
    "POST /admin/aprovar": rota_aprovar,
    "POST /admin/recusar": rota_recusar,
}


def handler(evento, contexto):
    rota = evento.get("routeKey", "")
    claims = claims_de(evento)
    ctx = {
        "claims": claims,
        "grupos": grupos_de(claims),
        "username": claims.get("cognito:username") or claims.get("sub"),
        "email": claims.get("email", "?"),
    }
    try:
        corpo = json.loads(evento.get("body") or "{}")
    except ValueError:
        corpo = {}

    # Auditoria: quem chamou o quê (fica no CloudWatch Logs)
    print(json.dumps({"auditoria": True, "rota": rota, "email": ctx["email"],
                      "grupos": sorted(ctx["grupos"]), "corpo": corpo}, ensure_ascii=False))

    funcao = ROTAS.get(rota)
    if not funcao:
        return resposta(404, {"erro": "Rota desconhecida."})
    try:
        return resposta(200, funcao(ctx, corpo))
    except Erro as e:
        return resposta(e.status, {"erro": e.mensagem})
    except Exception as e:  # erro inesperado: registra e devolve mensagem genérica
        print(json.dumps({"erro_interno": repr(e)}))
        return resposta(500, {"erro": "Erro interno. Veja os logs da funcao tcc-admin."})
