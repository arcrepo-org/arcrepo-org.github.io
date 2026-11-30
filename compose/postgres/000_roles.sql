-- Bootstrap av databasroller (ADR-0003). Körs EN gång av en klusteradministratör, inte av applikationen.
-- Lösenord sätts separat via hemlighetshantering, aldrig i denna fil:
--   ALTER ROLE arcrepo_migrator PASSWORD '<från secret store>';
--   ALTER ROLE arcrepo_app PASSWORD '<från secret store>';
-- Förutsätter att databasen redan finns och att den här sessionen är ansluten till den.

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'arcrepo_migrator') THEN
        CREATE ROLE arcrepo_migrator LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'arcrepo_app') THEN
        CREATE ROLE arcrepo_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;
END
$$;

-- Ingen annan än migratorn får skapa objekt i databasen.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
DO $$
BEGIN
    EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database());
    EXECUTE format('GRANT CONNECT, TEMPORARY ON DATABASE %I TO arcrepo_app', current_database());
    EXECUTE format('GRANT CONNECT, CREATE ON DATABASE %I TO arcrepo_migrator', current_database());
END
$$;
