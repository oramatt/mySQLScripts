-- ============================================================================
-- Oracle Database Multitenant Demo: PDB CONTAINERS Clause
-- ============================================================================
-- Author:
--   Matt DeMarco (matthew.demarco@oracle.com)
--
-- Objective:
--   Enable a common CDB user connected to CDB$ROOT to query data from
--   multiple Pluggable Databases (PDBs) using the CONTAINERS clause.
--
-- Run from SQL*Plus or SQLcl while connected to the CDB root as SYSDBA:
--   sqlplus / as sysdba @pdb_containers_clause_demo_v3.sql
--
-- Before running:
--   1. Edit pdb1 and pdb2 below to match two existing PDB names.
--   2. The script expects normal, unquoted Oracle identifiers for PDB names.
--   3. The target PDBs must be able to open READ WRITE.
-- ============================================================================

SET ECHO ON
SET FEEDBACK ON
SET VERIFY OFF
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 100
SET TRIMSPOOL ON
WHENEVER SQLERROR EXIT SQL.SQLCODE

-- ============================================================================
-- Customization section
-- ============================================================================

DEFINE pdb1            = TEST1
DEFINE pdb2            = TEST2
DEFINE demo_password   = Demo#2026
DEFINE report_user     = C##PDB_REPORT
DEFINE reader_user     = C##PDB_READER
DEFINE app_user        = APP_DEMO
DEFINE demo_table      = SALES_ORDERS
DEFINE demo_view       = SALES_ORDERS_V
DEFINE all_rows_view   = SALES_ORDERS_ALL_V

PROMPT
PROMPT ========================================================================
PROMPT PDB CONTAINERS Clause Demo
PROMPT ========================================================================
PROMPT Target PDB 1      : &&pdb1
PROMPT Target PDB 2      : &&pdb2
PROMPT Reporting user    : &&report_user
PROMPT Read-only user    : &&reader_user
PROMPT Application user  : &&app_user
PROMPT Demo table        : &&app_user..&&demo_table
PROMPT Demo view         : &&report_user..&&demo_view
PROMPT Root report view  : &&report_user..&&all_rows_view
PROMPT ========================================================================
PROMPT

-- ============================================================================
-- Validate that the script is being run from CDB$ROOT as SYSDBA.
-- ============================================================================

DECLARE
  l_con_name VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
  l_isdba    VARCHAR2(5)   := SYS_CONTEXT('USERENV', 'ISDBA');
BEGIN
  IF l_con_name <> 'CDB$ROOT' THEN
    RAISE_APPLICATION_ERROR(
      -20001,
      'Run this script from CDB$ROOT. Current container is ' || l_con_name || '.'
    );
  END IF;

  IF l_isdba <> 'TRUE' THEN
    RAISE_APPLICATION_ERROR(
      -20002,
      'Run this script as SYSDBA or another sufficiently privileged administrative user.'
    );
  END IF;

  DBMS_OUTPUT.PUT_LINE('Connected to CDB$ROOT as a SYSDBA session.');
END;
/

SHOW CON_NAME
SHOW USER

-- ============================================================================
-- Open the target PDBs READ WRITE if needed.
-- ============================================================================

DECLARE
  PROCEDURE open_pdb_read_write(p_pdb_name IN VARCHAR2) IS
    l_open_mode  VARCHAR2(30);
    l_restricted VARCHAR2(3);
    l_pdb_name   VARCHAR2(261);
  BEGIN
    l_pdb_name := DBMS_ASSERT.SIMPLE_SQL_NAME(UPPER(p_pdb_name));

    SELECT open_mode, restricted
    INTO   l_open_mode, l_restricted
    FROM   v$pdbs
    WHERE  name = UPPER(p_pdb_name);

    IF l_open_mode = 'READ WRITE' AND l_restricted = 'NO' THEN
      DBMS_OUTPUT.PUT_LINE(p_pdb_name || ' is already open READ WRITE.');
    ELSE
      DBMS_OUTPUT.PUT_LINE('Opening ' || p_pdb_name || ' READ WRITE...');

      BEGIN
        EXECUTE IMMEDIATE 'ALTER PLUGGABLE DATABASE ' || l_pdb_name || ' CLOSE IMMEDIATE';
      EXCEPTION
        WHEN OTHERS THEN
          NULL;
      END;

      EXECUTE IMMEDIATE 'ALTER PLUGGABLE DATABASE ' || l_pdb_name || ' OPEN READ WRITE';
    END IF;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20003, 'PDB ' || p_pdb_name || ' was not found.');
  END;
BEGIN
  open_pdb_read_write('&&pdb1');
  open_pdb_read_write('&&pdb2');
END;
/

COLUMN name FORMAT A25
COLUMN open_mode FORMAT A15
COLUMN restricted FORMAT A10

SELECT name, open_mode, restricted
FROM   v$pdbs
WHERE  name IN (UPPER('&&pdb1'), UPPER('&&pdb2'))
ORDER  BY name;

-- ============================================================================
-- Clean up prior demo users, if they exist.
-- ============================================================================

ALTER SESSION SET CONTAINER = CDB$ROOT;

BEGIN
  EXECUTE IMMEDIATE 'DROP USER &&reader_user CASCADE';
  DBMS_OUTPUT.PUT_LINE('Dropped existing common user &&reader_user.');
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE = -1918 THEN
      DBMS_OUTPUT.PUT_LINE('Common user &&reader_user did not exist.');
    ELSE
      RAISE;
    END IF;
END;
/

BEGIN
  EXECUTE IMMEDIATE 'DROP USER &&report_user CASCADE';
  DBMS_OUTPUT.PUT_LINE('Dropped existing common user &&report_user.');
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE = -1918 THEN
      DBMS_OUTPUT.PUT_LINE('Common user &&report_user did not exist.');
    ELSE
      RAISE;
    END IF;
END;
/

-- ============================================================================
-- Create common users.
--   &&report_user owns the root and PDB views used by the CONTAINERS clause.
--   &&reader_user is a read-only common user that receives SELECT on the root view.
-- ============================================================================

CREATE USER &&report_user IDENTIFIED BY "&&demo_password" CONTAINER=ALL;

GRANT CREATE SESSION,
      CREATE VIEW,
      SET CONTAINER
TO &&report_user CONTAINER=ALL;

CREATE USER &&reader_user IDENTIFIED BY "&&demo_password" CONTAINER=ALL;

GRANT CREATE SESSION
TO &&reader_user CONTAINER=ALL;

-- ----------------------------------------------------------------------------
-- Important security point for the demo:
--   CONTAINER=ALL makes the user and grant common, but it does not automatically
--   make PDB rows visible from CDB$ROOT through container-data-style queries.
--
--   We set CONTAINER_DATA for &&report_user now because that user owns and tests
--   the CONTAINERS-based objects.
--
--   We intentionally DO NOT set CONTAINER_DATA for &&reader_user yet. Later, the
--   script grants SELECT on the root reporting view to &&reader_user and shows
--   that SELECT alone is not enough: the query returns no rows until the reader
--   user's CONTAINER_DATA attribute includes the target PDBs.
-- ----------------------------------------------------------------------------

ALTER USER &&report_user
  SET CONTAINER_DATA = (CDB$ROOT, &&pdb1, &&pdb2)
  CONTAINER=CURRENT;

COLUMN username FORMAT A20
COLUMN default_attr FORMAT A12
COLUMN owner FORMAT A20
COLUMN object_name FORMAT A30
COLUMN all_containers FORMAT A15
COLUMN container_name FORMAT A20

PROMPT
PROMPT ========================================================================
PROMPT Current CONTAINER_DATA settings after creating common users
PROMPT   &&report_user has target PDB visibility.
PROMPT   &&reader_user intentionally does not yet have target PDB visibility.
PROMPT ========================================================================

SELECT username,
       default_attr,
       owner,
       object_name,
       all_containers,
       container_name
FROM   cdb_container_data
WHERE  username IN (UPPER('&&report_user'), UPPER('&&reader_user'))
ORDER  BY username, default_attr DESC, owner, object_name, container_name;

-- ============================================================================
-- Create local application data in PDB1.
-- ============================================================================

ALTER SESSION SET CONTAINER = &&pdb1;

BEGIN
  EXECUTE IMMEDIATE 'DROP USER &&app_user CASCADE';
  DBMS_OUTPUT.PUT_LINE('Dropped existing local user &&app_user in &&pdb1.');
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE = -1918 THEN
      DBMS_OUTPUT.PUT_LINE('Local user &&app_user did not exist in &&pdb1.');
    ELSE
      RAISE;
    END IF;
END;
/

CREATE USER &&app_user IDENTIFIED BY "&&demo_password";

GRANT CREATE SESSION,
      CREATE TABLE,
      UNLIMITED TABLESPACE
TO &&app_user;

CREATE TABLE &&app_user..&&demo_table (
  order_id      NUMBER PRIMARY KEY,
  customer_name VARCHAR2(50),
  order_amount  NUMBER(10,2)
);

INSERT INTO &&app_user..&&demo_table VALUES (101, 'Alpha Stores', 120.00);
INSERT INTO &&app_user..&&demo_table VALUES (102, 'Beta Retail',  240.00);
COMMIT;

GRANT SELECT ON &&app_user..&&demo_table TO &&report_user WITH GRANT OPTION;

-- ============================================================================
-- Create local application data in PDB2.
-- ============================================================================

ALTER SESSION SET CONTAINER = &&pdb2;

BEGIN
  EXECUTE IMMEDIATE 'DROP USER &&app_user CASCADE';
  DBMS_OUTPUT.PUT_LINE('Dropped existing local user &&app_user in &&pdb2.');
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE = -1918 THEN
      DBMS_OUTPUT.PUT_LINE('Local user &&app_user did not exist in &&pdb2.');
    ELSE
      RAISE;
    END IF;
END;
/

CREATE USER &&app_user IDENTIFIED BY "&&demo_password";

GRANT CREATE SESSION,
      CREATE TABLE,
      UNLIMITED TABLESPACE
TO &&app_user;

CREATE TABLE &&app_user..&&demo_table (
  order_id      NUMBER PRIMARY KEY,
  customer_name VARCHAR2(50),
  order_amount  NUMBER(10,2)
);

INSERT INTO &&app_user..&&demo_table VALUES (201, 'Gamma Corp', 300.00);
INSERT INTO &&app_user..&&demo_table VALUES (202, 'Delta Shop', 180.00);
COMMIT;

GRANT SELECT ON &&app_user..&&demo_table TO &&report_user WITH GRANT OPTION;

-- ============================================================================
-- Create same-named views as the common reporting user.
--   Root view: empty metadata view required by CONTAINERS.
--   PDB views : same-named views over local PDB application tables.
-- ============================================================================

CONNECT &&report_user/"&&demo_password"

SHOW USER
SHOW CON_NAME

ALTER SESSION SET CONTAINER = CDB$ROOT;

CREATE OR REPLACE VIEW &&demo_view AS
SELECT CAST(NULL AS NUMBER)       AS order_id,
       CAST(NULL AS VARCHAR2(50)) AS customer_name,
       CAST(NULL AS NUMBER(10,2)) AS order_amount
FROM   dual
WHERE  1 = 0;

ALTER SESSION SET CONTAINER = &&pdb1;

CREATE OR REPLACE VIEW &&demo_view AS
SELECT CAST(order_id AS NUMBER)       AS order_id,
       CAST(customer_name AS VARCHAR2(50)) AS customer_name,
       CAST(order_amount AS NUMBER(10,2))  AS order_amount
FROM   &&app_user..&&demo_table;

ALTER SESSION SET CONTAINER = &&pdb2;

CREATE OR REPLACE VIEW &&demo_view AS
SELECT CAST(order_id AS NUMBER)       AS order_id,
       CAST(customer_name AS VARCHAR2(50)) AS customer_name,
       CAST(order_amount AS NUMBER(10,2))  AS order_amount
FROM   &&app_user..&&demo_table;

-- ============================================================================
-- Query from CDB$ROOT across multiple PDBs using the CONTAINERS clause.
-- ============================================================================

ALTER SESSION SET CONTAINER = CDB$ROOT;

COLUMN pdb_name FORMAT A20
COLUMN customer_name FORMAT A20
COLUMN order_amount FORMAT 999,999,990.00

PROMPT
PROMPT ========================================================================
PROMPT Detail query across PDBs using CONTAINERS(&&demo_view)
PROMPT ========================================================================

SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       order_id,
       customer_name,
       order_amount
FROM   CONTAINERS(&&demo_view)
WHERE  con_id IN (
         con_name_to_id(UPPER('&&pdb1')),
         con_name_to_id(UPPER('&&pdb2'))
       )
ORDER  BY con_id, order_id;

PROMPT
PROMPT ========================================================================
PROMPT Aggregate query across PDBs using CONTAINERS(&&demo_view)
PROMPT ========================================================================

COLUMN total_amount FORMAT 999,999,990.00

SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       COUNT(*)                   AS order_count,
       SUM(order_amount)          AS total_amount
FROM   CONTAINERS(&&demo_view)
WHERE  con_id IN (
         con_name_to_id(UPPER('&&pdb1')),
         con_name_to_id(UPPER('&&pdb2'))
       )
GROUP  BY con_id, con_id_to_con_name(con_id)
ORDER  BY con_id;

-- ============================================================================
-- Create a root-level reporting view that hides the CONTAINERS clause from
-- downstream read-only users.
-- ============================================================================

CREATE OR REPLACE VIEW &&all_rows_view AS
SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       order_id,
       customer_name,
       order_amount
FROM   CONTAINERS(&&demo_view)
WHERE  con_id IN (
         con_name_to_id(UPPER('&&pdb1')),
         con_name_to_id(UPPER('&&pdb2'))
       );

GRANT SELECT ON &&all_rows_view TO &&reader_user;

PROMPT
PROMPT ========================================================================
PROMPT Root reporting view created: &&report_user..&&all_rows_view
PROMPT ========================================================================

SELECT *
FROM   &&all_rows_view
ORDER  BY con_id, order_id;

-- ============================================================================
-- Negative test: the read-only common user has SELECT on the root view, but does
-- not yet have CONTAINER_DATA visibility into the target PDBs.
--
-- Expected result: no rows selected.
-- This is intentional. The root view is valid and the object privilege exists,
-- but &&reader_user is only allowed to see root-level rows at this point. The
-- root &&demo_view is intentionally empty, so the result set is empty.
-- ============================================================================

CONNECT &&reader_user/"&&demo_password"

SHOW USER
SHOW CON_NAME

PROMPT
PROMPT ========================================================================
PROMPT Negative test: read-only user query before CONTAINER_DATA is enabled
PROMPT Expected result: no rows selected
PROMPT ========================================================================

COLUMN pdb_name FORMAT A20
COLUMN customer_name FORMAT A20
COLUMN order_amount FORMAT 999,999,990.00

SELECT *
FROM   &&report_user..&&all_rows_view
ORDER  BY con_id, order_id;

-- ============================================================================
-- Enable PDB row visibility for the read-only common user.
-- ============================================================================

CONNECT / AS SYSDBA

ALTER SESSION SET CONTAINER = CDB$ROOT;

PROMPT
PROMPT ========================================================================
PROMPT Enabling CONTAINER_DATA for &&reader_user
PROMPT ========================================================================

ALTER USER &&reader_user
  SET CONTAINER_DATA = (CDB$ROOT, &&pdb1, &&pdb2)
  CONTAINER=CURRENT;

COLUMN username FORMAT A20
COLUMN default_attr FORMAT A12
COLUMN owner FORMAT A20
COLUMN object_name FORMAT A30
COLUMN all_containers FORMAT A15
COLUMN container_name FORMAT A20

SELECT username,
       default_attr,
       owner,
       object_name,
       all_containers,
       container_name
FROM   cdb_container_data
WHERE  username = UPPER('&&reader_user')
ORDER  BY username, default_attr DESC, owner, object_name, container_name;

-- ============================================================================
-- Positive test: the same SELECT now returns PDB rows because CONTAINER_DATA
-- allows &&reader_user to see the target PDBs.
-- ============================================================================

CONNECT &&reader_user/"&&demo_password"

SHOW USER
SHOW CON_NAME

PROMPT
PROMPT ========================================================================
PROMPT Positive test: read-only user query after CONTAINER_DATA is enabled
PROMPT Expected result: rows from &&pdb1 and &&pdb2
PROMPT ========================================================================

COLUMN pdb_name FORMAT A20
COLUMN customer_name FORMAT A20
COLUMN order_amount FORMAT 999,999,990.00

SELECT *
FROM   &&report_user..&&all_rows_view
ORDER  BY con_id, order_id;

PROMPT
PROMPT ========================================================================
PROMPT Demo complete.
PROMPT ========================================================================
PROMPT
PROMPT Objects created:
PROMPT   Common user       : &&report_user
PROMPT   Read-only user    : &&reader_user
PROMPT   Local PDB schema  : &&app_user in &&pdb1 and &&pdb2
PROMPT   Local PDB table   : &&app_user..&&demo_table in &&pdb1 and &&pdb2
PROMPT   CONTAINERS view   : &&report_user..&&demo_view in CDB$ROOT, &&pdb1, and &&pdb2
PROMPT   Root report view  : &&report_user..&&all_rows_view in CDB$ROOT
PROMPT
PROMPT To clean up later, connect to CDB$ROOT as SYSDBA and run:
PROMPT   DROP USER &&reader_user CASCADE;
PROMPT   DROP USER &&report_user CASCADE;
PROMPT   ALTER SESSION SET CONTAINER = &&pdb1;
PROMPT   DROP USER &&app_user CASCADE;
PROMPT   ALTER SESSION SET CONTAINER = &&pdb2;
PROMPT   DROP USER &&app_user CASCADE;
PROMPT ========================================================================

EXIT
