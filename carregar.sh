#!/usr/bin/env bash
# Cria o esquema, carrega os dados fictícios e roda os testes num banco Postgres VAZIO.
# Uso: DATABASE_URL=postgresql://usuario:senha@localhost:5432/banco bash carregar.sh
set -euo pipefail
cd "$(dirname "$0")"
: "${DATABASE_URL:?defina DATABASE_URL com um banco vazio}"
export PGOPTIONS="-c client_min_messages=warning"
rodar() { psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 "$@"; }

if [ "$(rodar -Atc "select to_regclass('public.clientes') is not null or to_regclass('auth.users') is not null")" = t ]; then
  echo "Este banco já tem tabelas do projeto ou do Supabase. Use um banco vazio." >&2
  exit 1
fi

echo "== Esquema"
for f in sql/*.sql; do echo "   $f"; rodar -1 -f "$f"; done

echo "== Dados fictícios"
TABELAS="configuracoes clientes dependentes sugestoes_unificacao tratores implementos operadores tipos_servico precos
         servicos mensalidades pagamentos despesas manutencoes caixa_lancamentos"
{
  echo "set app.importando = '1';"
  echo "\\i dados/usuarios.sql"
  for t in $TABELAS; do
    echo "\\copy public.$t ($(head -n 1 "dados/csv/$t.csv")) from 'dados/csv/$t.csv' with (format csv, header, encoding 'UTF8')"
  done
  # Os ids vieram dos arquivos: as sequências continuam a partir do maior
  for t in $TABELAS; do
    [ "$t" = configuracoes ] || echo "select setval(pg_get_serial_sequence('public.$t', 'id'), (select max(id) from public.$t)) \\g /dev/null"
  done
} | rodar -1 -f -

echo "== Uso simulado"
rodar -o /dev/null -f dados/simular_uso.sql

echo "== Testes"
rodar -o /dev/null -f testes/testes.sql 2>&1 | sed "s/^psql:[^ ]* WARNING:  /   /"
echo "Tudo certo."
