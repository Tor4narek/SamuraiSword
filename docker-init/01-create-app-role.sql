DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'samurai_app') THEN
    CREATE ROLE samurai_app LOGIN PASSWORD 'samurai_app';
  END IF;
END
$$;

REVOKE ALL ON DATABASE samurai_sword FROM PUBLIC;
GRANT CONNECT ON DATABASE samurai_sword TO samurai_app;

