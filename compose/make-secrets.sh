#!/usr/bin/env bash
# Skapar hemligheterna för deploy/compose (M5.2, ADR-0026) i en katalog som bara ägaren kan läsa.
#
#   deploy/compose/make-secrets.sh <katalog> <värdnamn>[,<fler namn>...]
#
# Exempel: make-secrets.sh ./secrets arcrepo.example.com
#
# Skapar slumpade lösenord för PostgreSQL-rollerna och S3, anslutningssträngar, S3-identiteten för SeaweedFS,
# Data Protection-certifikatet (PFX med lösenord) och ett TLS-certifikat för lastbalanseraren, utfärdat av en egen CA
# (ca.crt delas ut till klienterna). Ett eget TLS-certifikat från organisationens CA kan läggas som tls.crt och tls.key
# i stället.
#
# Inget skrivs till stdout utom filnamnen. Kräver bash och openssl. Befintliga filer skrivs aldrig över.
set -euo pipefail

dir="${1:?Ange katalogen för hemligheterna}"
names="${2:?Ange värdnamnet (eller flera, kommaseparerade) för lastbalanseraren}"
umask 077
mkdir -p "$dir"
cd "$dir"

if [ -e postgres_password ]; then
  echo "Katalogen har redan hemligheter: $dir. Inget ändrat." >&2
  exit 1
fi

rand() { openssl rand -hex 24; }

pg_pw="$(rand)"; migrator_pw="$(rand)"; app_pw="$(rand)"; s3_key="$(rand)"; dp_pw="$(rand)"

printf '%s\n' "$pg_pw" > postgres_password
printf '%s\n' "$migrator_pw" > arcrepo_migrator_password
printf '%s\n' "$app_pw" > arcrepo_app_password
printf 'Host=postgres;Port=5432;Database=arcrepo;Username=arcrepo_migrator;Password=%s\n' "$migrator_pw" > migrator_connection
printf 'Host=postgres;Port=5432;Database=arcrepo;Username=arcrepo_app;Password=%s\n' "$app_pw" > app_connection
printf '%s\n' "$s3_key" > s3_secret_key
printf '{"identities":[{"name":"arcrepo","credentials":[{"accessKey":"arcrepo","secretKey":"%s"}],"actions":["Read","Write","List","Tagging","Admin"]}]}\n' "$s3_key" > s3_config.json
printf '%s\n' "$dp_pw" > dataprotection_password

# Data Protection: nyckelringen i PG skyddas med detta certifikat (ADR-0004). Säkerhetskopieras separat (ADR-0013).
openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes -subj "/CN=ArcRepo Data Protection" \
  -keyout dp.key -out dp.crt 2>/dev/null
openssl pkcs12 -export -inkey dp.key -in dp.crt -out dataprotection.pfx -passout "pass:$dp_pw" \
  -keypbe AES-256-CBC -certpbe AES-256-CBC -macalg sha256
rm -f dp.key dp.crt

# TLS för lastbalanseraren: egen CA och servercertifikat med alla namn som SAN.
san=""
IFS=',' read -ra hosts <<< "$names"
for h in "${hosts[@]}"; do
  if [[ "$h" =~ ^[0-9.]+$ ]]; then san="${san:+$san,}IP:$h"; else san="${san:+$san,}DNS:$h"; fi
done
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -days 3650 -nodes \
  -subj "/CN=ArcRepo CA" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -keyout ca.key -out ca.crt 2>/dev/null
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -nodes -subj "/CN=${hosts[0]}" \
  -keyout tls.key -out tls.csr 2>/dev/null
printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=critical,CA:FALSE\n' "$san" > tls.ext
openssl x509 -req -in tls.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 -sha256 -extfile tls.ext -out tls.crt 2>/dev/null
rm -f tls.csr tls.ext ca.srl
# CA-nyckeln behövs bara för att utfärda nya servercertifikat. Flytta den offline.
mv ca.key ca.key.offline

# Containrarna kör som andra användare än ägaren (app 1654, postgres 999, nginx 101). Hemligheterna monteras som
# enskilda filer, så katalogen kan förbli 0700 medan filerna är läsbara.
chmod 0444 postgres_password arcrepo_migrator_password arcrepo_app_password migrator_connection app_connection \
  s3_secret_key s3_config.json dataprotection_password dataprotection.pfx tls.crt tls.key ca.crt
chmod 0400 ca.key.offline
ls -1
