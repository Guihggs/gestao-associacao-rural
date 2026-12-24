#!/usr/bin/env python3
"""Gera os dados fictícios em dados/csv/. Só usa a biblioteca padrão.

Nada aqui vem de dados reais: nomes, telefones, preços e quantidades são inventados.
A semente e a data-base são fixas, então rodar de novo produz os mesmos arquivos.
"""
import csv
import random
import uuid
from collections import defaultdict
from datetime import date, timedelta
from pathlib import Path

SAIDA = Path(__file__).resolve().parent / "csv"
INICIO = date(2024, 1, 1)
HOJE = date(2026, 12, 20)            # data-base: nada foi realizado depois dela
FIM_CONTROLE = date(2025, 12, 31)    # até aqui a planilha antiga soma os recebimentos por mês
FIM_PLANILHA = date(2026, 6, 30)     # até aqui os registros têm origem "planilha"

r = random.Random(2026)
tab = defaultdict(list)


def add(tabela, /, **campos):
    campos = {"id": len(tab[tabela]) + 1, **campos}
    tab[tabela].append(campos)
    return campos


def reais(centavos):
    return f"{centavos // 100}.{centavos % 100:02d}"


def mes_seguinte(d):
    return date(d.year + d.month // 12, d.month % 12 + 1, 1)


def meses(ini, fim):
    d = ini.replace(day=1)
    while d <= fim:
        yield d
        d = mes_seguinte(d)


def fim_do_mes(d):
    return mes_seguinte(d) - timedelta(days=1)


_fones = iter(range(1, 10_000))


def telefone():
    return f"(00) 90000-{next(_fones):04d}"      # o DDD 00 não existe


# ---------- Cadastros ----------
PRENOMES = """Ana Bento Carla Davi Elisa Fábio Gilda Heitor Iara Jonas Karina Lauro Marta Nilo Olga Paulo
Quitéria Raul Sônia Tomás Úrsula Valdir Wanda Xavier Yara Zeca""".split()
# Sobrenomes de árvores, para ficar claro que as pessoas não existem
ARVORES = """Jatobá Aroeira Cedro Umbuzeiro Juazeiro Angico Baraúna Mulungu Cajueiro Sucupira Pequizeiro
Jequitibá Embaúba Imburana Catingueira Paineira""".split()

combinacoes = [f"{p} {a} {b}" for p in PRENOMES for a in ARVORES for b in ARVORES if a != b]
r.shuffle(combinacoes)
nomes = iter(combinacoes)
SITIOS = ["Boa Vista", "Lagoa Seca", "Pedra Alta", "Riacho Fundo", "Três Marcos", "Várzea Nova"]

for i in range(110):
    associado = i < 70
    filiado = date(2015, 1, 1) + timedelta(days=r.randrange(4200)) if associado else None
    situacao = r.choices(["ATIVO", "TRANCADO", "DESASSOCIADO"], [88, 5, 7])[0] if associado else None
    add("clientes", nome=next(nomes), apelido=None, telefone=telefone() if r.random() < .9 else None,
        associado=associado, interno=False, ativo=situacao != "DESASSOCIADO",
        matricula=1001 + i if associado else None, filiado_em=filiado,
        nascimento=date(1945, 1, 1) + timedelta(days=r.randrange(20000)) if associado else None,
        situacao=situacao, propriedade="Sítio " + r.choice(SITIOS),
        area_ha=f"{r.uniform(1, 30):.3f}", municipio="Vila Exemplo", observacoes=None, origem="planilha")
externos = list(tab["clientes"])
propensao = {c["id"]: r.choices([.97, .85, .5], [70, 20, 10])[0] for c in externos}   # chance de pagar

# Três associados que também aparecem com nome curto, como acontece em planilhas
duplicados = []
for c in r.sample(externos[:70], 3):
    partes = c["nome"].split()
    d = add("clientes", nome=f"{partes[0]} {partes[1][0]}.", apelido=None, telefone=None, associado=False, interno=False,
            ativo=True, matricula=None, filiado_em=None, nascimento=None, situacao=None, propriedade=None, area_ha=None,
            municipio=None, observacoes=None, origem="planilha")
    propensao[d["id"]] = .8
    duplicados.append(d)
    add("sugestoes_unificacao", cliente_a=d["id"], cliente_b=c["id"], motivo="Primeiro nome igual e inicial compatível")
interno = add("clientes", nome="Associação (uso próprio)", apelido=None, telefone=None, associado=False, interno=True,
              ativo=True, matricula=None, filiado_em=None, nascimento=None, situacao=None, propriedade=None, area_ha=None,
              municipio=None, observacoes=None, origem="planilha")

for c in r.sample(externos[:70], 20):
    for _ in range(r.choice([1, 1, 2])):
        add("dependentes", cliente_id=c["id"], nome=f"{r.choice(PRENOMES)} {c['nome'].split()[-1]}",
            parentesco="filho(a)", nascimento=date(2008, 1, 1) + timedelta(days=r.randrange(5500)))

for nome, modelo, ano, intervalo in [("Trator Azul", "Modelo A 75 cv", 2014, 250), ("Trator Verde", "Modelo B 85 cv", 2019, 250),
                                     ("Trator Laranja", "Modelo C 60 cv", 2010, 200)]:
    add("tratores", nome=nome, modelo=modelo, ano=ano, status="ativo", intervalo_revisao_horas=intervalo)
for nome in ["Arado", "Grade", "Plantadeira", "Roçadeira", "Carreta"]:
    add("implementos", nome=nome)
for i in range(5):
    add("operadores", nome=next(nomes), telefone=telefone(), valor_hora="22.00", ativo=i < 4)

# nome, unidade, preço inicial em centavos, implemento, peso no sorteio
TIPOS = [("Aração", "hora", 13000, 1, 30), ("Gradagem", "hora", 12500, 2, 30), ("Plantio", "hora", 15000, 3, 15),
         ("Roçagem", "hora", 11500, 4, 15), ("Transporte", "diaria", 60000, 5, 6)]
REAJUSTE = date(2025, 7, 1)
preco = {}
for nome, unidade, valor, _, _ in TIPOS:
    t = add("tipos_servico", nome=nome, unidade=unidade)
    for desde, v in [(INICIO, valor), (REAJUSTE, valor + valor // 10)]:
        add("precos", tipo_servico_id=t["id"], trator_id=None, valor=reais(v), vigente_desde=desde)
        preco[t["id"], None, desde] = v
# O Trator Verde tem preço próprio para aração
for desde, v in [(INICIO, 14500), (REAJUSTE, 16000)]:
    add("precos", tipo_servico_id=1, trator_id=2, valor=reais(v), vigente_desde=desde)
    preco[1, 2, desde] = v


def preco_em(tipo, trator, d):
    desde = REAJUSTE if d >= REAJUSTE else INICIO
    return preco.get((tipo, trator, desde), preco[tipo, None, desde])


# ---------- Serviços e seus pagamentos ----------
def pagar(cliente, d, centavos, origem, **ref):
    novo = d > FIM_PLANILHA
    forma = r.choices(["pix", "dinheiro"], [75, 25])[0] if novo else None
    add("pagamentos", cliente_id=cliente, servico_id=ref.get("servico"), mensalidade_id=ref.get("mensalidade"), data=d,
        data_estimada=ref.get("estimada", False), valor=reais(centavos), forma=forma,
        conta=("caixa" if forma == "dinheiro" else "banco") if novo else None,
        recebedor="Tesouraria" if novo else None, origem="sistema" if novo else origem)


SAFRA = {1: .7, 2: .6, 3: .5, 4: .35, 5: .2, 6: .15, 7: .15, 8: .2, 9: .35, 10: .55, 11: .7, 12: .7}
horimetro = {1: 3200.0, 2: 1100.0, 3: 5400.0}
uso_mes = defaultdict(float)
proxima_revisao = {t["id"]: horimetro[t["id"]] + t["intervalo_revisao_horas"] for t in tab["tratores"]}
clientes_servico = externos + duplicados
pesos = [r.paretovariate(1.3) for _ in clientes_servico]          # poucos clientes concentram muitos serviços

dia = INICIO
while dia <= HOJE:
    for t in (1, 2, 3):
        if dia.weekday() == 6 or r.random() > SAFRA[dia.month] * (1.0 if t < 3 else .6):
            continue
        for _ in range(r.choice([1, 1, 2])):
            uso_proprio = r.random() < .02
            cliente = interno if uso_proprio else r.choices(clientes_servico, pesos)[0]
            tipo = r.choices(range(1, 6), [x[4] for x in TIPOS])[0]
            por_hora = TIPOS[tipo - 1][1] == "hora"
            origem = "planilha" if dia <= FIM_PLANILHA else "sistema"
            unit = preco_em(tipo, t, dia)
            motivos = []
            ini = fim = horas = None
            if por_hora:
                ini = horimetro[t]
                sorte = r.random()
                if sorte < .008:
                    ini = round(ini + r.uniform(1, 6), 1)
                    motivos.append("Horímetro com salto")
                elif sorte < .012:
                    ini = round(ini - .3, 1)
                    motivos.append("Horímetro sobreposto")
                horas = r.randrange(5, 46) / 10
                fim = round(ini + horas, 1)
                horimetro[t] = fim
                uso_mes[t, dia.replace(day=1)] += horas
            total = 0 if uso_proprio else round(unit * horas) if por_hora else unit
            desconto = total // 10 if total and r.random() < .04 else 0
            s = add("servicos", data=dia, trator_id=t, implemento_id=TIPOS[tipo - 1][3], operador_id=r.randint(1, 5 if dia.year < 2026 else 4),
                    cliente_id=cliente["id"], tipo_servico_id=tipo, status="realizado", unidade=TIPOS[tipo - 1][1],
                    horimetro_inicial=ini, horimetro_final=fim, horas=horas, valor_unitario=reais(unit), valor_total=reais(total),
                    desconto=reais(desconto), desconto_motivo="Pagamento à vista" if desconto else None, interno=uso_proprio,
                    revisar=False, motivo_revisao=None, origem=origem)
            devido = total - desconto
            if devido and r.random() < propensao[cliente["id"]]:
                modo = r.choices(["total", "duas", "parcial", "a_mais"], [82, 10, 6, 2])[0]
                partes = {"total": [devido], "duas": [devido // 2, devido - devido // 2],
                          "parcial": [devido // 2], "a_mais": [devido + 1000]}[modo]
                quando = dia
                for p in partes:
                    estimada = origem == "planilha" and r.random() < .05
                    if not estimada:
                        quando = quando + timedelta(days=int(r.expovariate(1 / 18)))
                    if quando <= HOJE:
                        pagar(cliente["id"], quando, p, "planilha", servico=s["id"], estimada=estimada)
                        if modo == "a_mais":
                            motivos.append("Pagamento maior que o valor do serviço")
            if motivos:
                s.update(revisar=True, motivo_revisao="; ".join(motivos))
        if horimetro[t] >= proxima_revisao[t]:
            valor = r.randrange(60000, 110000, 1000)
            add("manutencoes", trator_id=t, data=dia, horimetro=horimetro[t], tipo="revisao", descricao="Revisão periódica", valor=reais(valor))
            add("despesas", data=dia, categoria="manutencao", descricao="Revisão periódica", valor=reais(valor), trator_id=t, litros=None,
                fornecedor="Oficina Exemplo", conta="banco", origem="planilha" if dia <= FIM_PLANILHA else "sistema")
            proxima_revisao[t] = horimetro[t] + tab["tratores"][t - 1]["intervalo_revisao_horas"]
    dia += timedelta(days=1)

for k in range(8):     # seis agendados e dois cancelados
    cancelado = k >= 6
    d = HOJE - timedelta(days=5 + k) if cancelado else HOJE + timedelta(days=2 + 2 * k)
    add("servicos", data=d, trator_id=k % 3 + 1, implemento_id=2, operador_id=1, cliente_id=externos[k]["id"], tipo_servico_id=2,
        status="cancelado" if cancelado else "agendado", unidade="hora", valor_unitario=reais(preco_em(2, k % 3 + 1, d)),
        valor_total="0.00", desconto="0.00", interno=False, revisar=False, origem="sistema")

# ---------- Mensalidades ----------
MENSALIDADE = 3500
for c in externos[:70]:
    ultimo = {"ATIVO": HOJE, "TRANCADO": date(2026, 3, 1), "DESASSOCIADO": date(2025, 5, 1)}[c["situacao"]]
    for m in meses(max(INICIO, c["filiado_em"]), ultimo):
        origem = "planilha" if m <= FIM_PLANILHA else "sistema"
        x = add("mensalidades", cliente_id=c["id"], competencia=m, valor=reais(MENSALIDADE), vencimento=m.replace(day=10), origem=origem)
        d = m + timedelta(days=r.randrange(0, 40))
        if d <= HOJE and r.random() < propensao[c["id"]]:
            pagar(c["id"], d, MENSALIDADE, "planilha_mensalidades", mensalidade=x["id"])

# ---------- Despesas e livro-caixa ----------
def despesa(d, categoria, descricao, centavos, conta, trator=None, litros=None, fornecedor=None):
    if d <= HOJE:
        add("despesas", data=d, categoria=categoria, descricao=descricao, valor=reais(centavos), trator_id=trator, litros=litros,
            fornecedor=fornecedor, conta=conta, origem="planilha" if d <= FIM_PLANILHA else "sistema")


def lancamento(d, conta, tipo, categoria, descricao, centavos, grupo=None, chave=None):
    add("caixa_lancamentos", data=d, conta=conta, tipo=tipo, categoria=categoria, descricao=descricao, fornecedor=None,
        valor=reais(centavos), grupo=grupo, origem="livro_caixa" if chave else "sistema", chave_importacao=chave)


recebido = defaultdict(int)
for p in tab["pagamentos"]:
    if p["data"] <= FIM_CONTROLE:
        cat = "servicos_trator" if p["servico_id"] else "mensalidades"
        recebido[p["data"].replace(day=1), cat] += int(p["valor"].replace(".", ""))

for m in meses(INICIO, HOJE):
    horas_mes = 0
    for t in (1, 2, 3):
        h = uso_mes[t, m]
        horas_mes += h
        if h:
            litros = round(h * r.uniform(6, 8), 1)
            despesa(m + timedelta(days=r.randrange(5, 19)), "diesel", "Abastecimento", round(litros * r.randrange(590, 640)), "banco", t, litros, "Posto Exemplo")
        if r.random() < .18:
            despesa(m + timedelta(days=r.randrange(0, 19)), "pecas", "Reposição de peças", r.randrange(15000, 180000, 500), "banco", t, None, "Peças Exemplo")
    despesa(m + timedelta(days=18), "operador", "Pagamento dos operadores", round(horas_mes * 2200), "caixa")
    despesa(m + timedelta(days=9), "administrativa", "Energia, internet e material", r.randrange(35000, 60000, 100), "caixa")
    if m.month == 3:
        despesa(m + timedelta(days=14), "seguro", "Seguro anual dos tratores", 420000, "banco", None, None, "Seguradora Exemplo")
    for cat, nome in [("servicos_trator", "Recebimentos dos tratores no mês"), ("mensalidades", "Mensalidades recebidas no mês")]:
        if recebido[m, cat]:
            lancamento(fim_do_mes(m), "banco", "entrada", cat, nome, recebido[m, cat], chave=f"lc-{m:%Y-%m}-{cat}")
    # Transferência do banco para o caixa: duas pontas com o mesmo grupo
    g = uuid.UUID(int=r.getrandbits(128), version=4)
    valor = round(horas_mes * 2200 / 10000) * 10000 + 60000
    for conta, tipo in [("banco", "saida"), ("caixa", "entrada")]:
        lancamento(m + timedelta(days=4), conta, tipo, "transferencia", "Reforço do caixa", valor, grupo=g)
lancamento(date(2025, 8, 15), "banco", "entrada", "convenio", "Convênio de apoio (fictício)", 1500000)
lancamento(date(2026, 5, 20), "caixa", "entrada", "doacao", "Bazar da associação", 185000)

tab["configuracoes"] = [
    dict(chave="nome_associacao", valor="Associação Rural Exemplo", descricao="Nome nos recibos"),
    dict(chave="valor_mensalidade", valor=reais(MENSALIDADE), descricao="Valor mensal por associado"),
    dict(chave="dia_vencimento", valor="10", descricao="Dia de vencimento da mensalidade"),
    dict(chave="data_saldo_inicial", valor=INICIO, descricao="Data dos saldos iniciais"),
    dict(chave="saldo_inicial_banco", valor="20000.00", descricao="Saldo do banco na data inicial"),
    dict(chave="saldo_inicial_caixa", valor="3000.00", descricao="Saldo do caixa na data inicial")]

SAIDA.mkdir(exist_ok=True)
for nome, linhas in tab.items():
    colunas = list(dict.fromkeys(c for linha in linhas for c in linha))
    with open(SAIDA / f"{nome}.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, colunas, lineterminator="\n")
        w.writeheader()
        w.writerows(linhas)
    print(f"{nome:22} {len(linhas):5}")
