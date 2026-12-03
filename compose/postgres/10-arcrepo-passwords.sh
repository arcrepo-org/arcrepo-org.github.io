#!/bin/sh
# Körs en gång av PostgreSQL-imagen vid första starten (tom datakatalog), efter 000_roles.sql (ADR-0003, M5.2).
# psql läser lösenorden från Compose-hemligheterna själv (\set med backticks), så att de aldrig står i en kommandorad
# (/proc) eller logg, och citerar dem som literaler.
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\set migrator_pw `cat /run/secrets/arcrepo_migrator_password`
\set app_pw `cat /run/secrets/arcrepo_app_password`
ALTER ROLE arcrepo_migrator PASSWORD :'migrator_pw';
ALTER ROLE arcrepo_app PASSWORD :'app_pw';
SQL
