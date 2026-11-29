#!/bin/sh
# Spike #22: download Simples.zip for one month, the ECF entity files and
# their dictionaries from the public Receita Federal WebDAV share.
# Usage: sh download.sh <month> <dir>
set -eu
month="$1"
dir="$2"
root="https://arquivos.receitafederal.gov.br/public.php/webdav/"
token="gn672Ad4CF8N6TK"
ecf="Dados/Obrigacoes_Acessorias/ECF/"
get() { curl -sS -f --retry 5 -u "$token:" -o "$dir/$(basename "$1")" "$root$1"; }
mkdir -p "$dir"
get "Dados/Cadastros/CNPJ/$month/Simples.zip"
for f in imunes-e-isentas lucro-arbitrado lucro-presumido lucro-real; do
  get "${ecf}entidades-$f.zip"
  get "${ecf}entidades-regime-tributario-dicionarios/entidades-$f-dicionario.csv"
done
