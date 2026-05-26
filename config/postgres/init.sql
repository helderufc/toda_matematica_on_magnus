-- Cria os bancos auxiliares (production e test); o _development é criado pelo POSTGRES_DB.
SELECT 'CREATE DATABASE toda_matematica_production'
  WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'toda_matematica_production')\gexec

SELECT 'CREATE DATABASE toda_matematica_test'
  WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'toda_matematica_test')\gexec
