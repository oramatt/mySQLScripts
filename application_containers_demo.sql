--==============================================================================
-- Oracle Application Container Demo  -  SQL Script
--==============================================================================
-- Companion SQL for the deck:
--   "Oracle Application Container Architecture - Getting Started"
--
-- This script implements every demo step shown in the deck appendix, in order.
-- It is intended for learning and demonstration purposes. Adjust names,
-- passwords, tablespaces, file paths, and security settings for your
-- environment before running.
--
-- Demo environment assumptions:
--   CDB Name:          FREE
--   Application Root:  app_root
--   Application Seed:  app_root$SEED        (auto-named from the App Root)
--   Application PDBs:  sales_pdb1, sales_pdb2
--   Application Name:  sales_app
--   Application User:  sales_app_user
--
-- Connect as a privileged user (e.g. SYS AS SYSDBA) before running:
--   $ sqlplus sys/<password>@FREE as sysdba    (SQL*Plus)
--   $ sql    sys/<password>@FREE as sysdba    (SQLcl)
--
-- Sections containing SQL*Plus / SQLcl client commands (SHOW, DESC) will only
-- run cleanly under SQL*Plus or SQLcl, not pure JDBC clients.
--
-- ---------------------------------------------------------------------------
-- WARNING: Section 21 at the end of this script DROPS the Application PDBs,
-- Application Seed, and Application Root - effectively removing the entire
-- demo environment. Do NOT run Section 21 unless you intend to clean up.
-- ---------------------------------------------------------------------------
--==============================================================================


--------------------------------------------------------------------------------
-- 01. Check Current Container
--------------------------------------------------------------------------------
-- Confirms where you are connected and which PDBs already exist.

SHOW CON_NAME;

SELECT name, open_mode, con_id
FROM   v$pdbs
ORDER BY con_id;


--------------------------------------------------------------------------------
-- 02. Create an Application Root
--------------------------------------------------------------------------------
-- Connect to the CDB root, then create the Application Root.

ALTER SESSION SET CONTAINER = CDB$ROOT;

CREATE PLUGGABLE DATABASE app_root
  AS APPLICATION CONTAINER
  ADMIN USER app_admin IDENTIFIED BY "MyPassword_123";

-- Open the Application Root and save its open state so it auto-opens on restart.

ALTER PLUGGABLE DATABASE app_root OPEN;

ALTER PLUGGABLE DATABASE app_root SAVE STATE;


--------------------------------------------------------------------------------
-- 03. Connect to the Application Root
--------------------------------------------------------------------------------

ALTER SESSION SET CONTAINER = app_root;

SHOW CON_NAME;
SHOW USER;


--------------------------------------------------------------------------------
-- 04. Begin Application Install (opens the capture window for version 1.0)
--------------------------------------------------------------------------------
-- All DDL/DML executed between BEGIN INSTALL and END INSTALL becomes part
-- of the application definition and will be replayed during PDB sync.

ALTER PLUGGABLE DATABASE APPLICATION sales_app
BEGIN INSTALL '1.0';


--------------------------------------------------------------------------------
-- 05. Create an Application Common User
--------------------------------------------------------------------------------
-- Inspect existing tablespaces in the Application Root.

SELECT tablespace_name,
       contents,
       status
FROM   dba_tablespaces
ORDER BY tablespace_name;

-- Create a dedicated application tablespace.

CREATE BIGFILE TABLESPACE app_data
  DATAFILE SIZE 100M
  AUTOEXTEND ON NEXT 100M MAXSIZE 2G;

-- Create the application common user.
-- CONTAINER = ALL makes this an application common user, available in
-- the Application Root and every Application PDB belonging to it.

CREATE USER sales_app_user
  IDENTIFIED BY "MyPassword_123"
  DEFAULT TABLESPACE app_data
  TEMPORARY TABLESPACE TEMP
  QUOTA UNLIMITED ON app_data
  CONTAINER = ALL;

-- Grant privileges to the application user (also commonly, across the container).

GRANT CREATE SESSION,
      CREATE TABLE,
      CREATE VIEW,
      CREATE PROCEDURE,
      DB_DEVELOPER_ROLE
TO sales_app_user
CONTAINER = ALL;


--------------------------------------------------------------------------------
-- 05a. Optional Quota Fix (only run if the user was created without quota)
--------------------------------------------------------------------------------
-- Use this if you see ORA-01950 errors during inserts later.
--
-- ALTER SESSION SET CONTAINER = app_root;
--
-- ALTER USER sales_app_user
--   DEFAULT TABLESPACE app_data
--   TEMPORARY TABLESPACE TEMP
--   QUOTA UNLIMITED ON app_data;
--
-- -- Or for smaller demos:
-- ALTER USER sales_app_user
--   QUOTA 100M ON app_data;


--------------------------------------------------------------------------------
-- 06. Create Shared Metadata Table (SHARING = METADATA)
--------------------------------------------------------------------------------
-- Same structure in every Application PDB, but separate rows per PDB.

CREATE TABLE sales_app_user.product_catalog
SHARING = METADATA
(
  product_id   NUMBER GENERATED BY DEFAULT AS IDENTITY,
  product_name VARCHAR2(100) NOT NULL,
  category     VARCHAR2(50),
  list_price   NUMBER(10,2),
  CONSTRAINT product_catalog_pk PRIMARY KEY (product_id)
);


--------------------------------------------------------------------------------
-- 07. Create Shared Data Table (SHARING = DATA)
--------------------------------------------------------------------------------
-- Structure and rows are stored once in the Application Root and shared
-- read-only with all Application PDBs.

CREATE TABLE sales_app_user.tax_codes
SHARING = DATA
(
  tax_code    VARCHAR2(20) PRIMARY KEY,
  description VARCHAR2(100),
  tax_rate    NUMBER(5,2)
);

-- Insert shared reference data.

INSERT INTO sales_app_user.tax_codes
  (tax_code, description, tax_rate)
VALUES
  ('STANDARD', 'Standard tax rate', 6.25);

INSERT INTO sales_app_user.tax_codes
  (tax_code, description, tax_rate)
VALUES
  ('REDUCED', 'Reduced tax rate', 2.50);

COMMIT;


--------------------------------------------------------------------------------
-- 08. Create Local Tenant Table (SHARING = METADATA)
--------------------------------------------------------------------------------
-- Each Application PDB gets the same definition but stores tenant-specific rows.

CREATE TABLE sales_app_user.customer_orders
SHARING = METADATA
(
  order_id     NUMBER GENERATED BY DEFAULT AS IDENTITY,
  customer_id  NUMBER NOT NULL,
  product_id   NUMBER NOT NULL,
  order_amount NUMBER(10,2),
  order_ts     TIMESTAMP DEFAULT SYSTIMESTAMP,
  CONSTRAINT customer_orders_pk PRIMARY KEY (order_id)
);


--------------------------------------------------------------------------------
-- 09. Create Tenant Data Generator Package
--------------------------------------------------------------------------------
-- This package becomes part of the shared application definition.
-- After Application PDBs are synchronized, each tenant can execute the same
-- package to generate local tenant data.

-- Package spec
CREATE OR REPLACE PACKAGE sales_app_user.demo_data_gen
AS
  PROCEDURE generate_orders(
    p_row_count IN NUMBER DEFAULT 100
  );
END;
/

-- Package body
CREATE OR REPLACE PACKAGE BODY sales_app_user.demo_data_gen
AS
  PROCEDURE generate_orders(
    p_row_count IN NUMBER DEFAULT 100
  )
  IS
  BEGIN
    FOR i IN 1 .. p_row_count LOOP
      INSERT INTO sales_app_user.customer_orders
        (customer_id,
         product_id,
         order_amount)
      VALUES
        (
          TRUNC(DBMS_RANDOM.VALUE(1000, 9999)),
          TRUNC(DBMS_RANDOM.VALUE(1, 25)),
          ROUND(DBMS_RANDOM.VALUE(10, 5000), 2)
        );

      IF MOD(i,1000)=0 THEN
        COMMIT;
      END IF;

    END LOOP;

    COMMIT;
  END generate_orders;
END;
/


--------------------------------------------------------------------------------
-- 10. Create Shared PL/SQL Utility Package
--------------------------------------------------------------------------------
-- Grant the shared user access to the dictionary view first.

GRANT SELECT ON SYS.DBA_APPLICATIONS TO sales_app_user;

-- Package spec
CREATE OR REPLACE PACKAGE sales_app_user.sales_util
AS
  FUNCTION app_version RETURN VARCHAR2;
END;
/

-- Package body
CREATE OR REPLACE PACKAGE BODY sales_app_user.sales_util
AS
  FUNCTION app_version RETURN VARCHAR2
  IS
    l_version VARCHAR2(4000);
  BEGIN
    SELECT app_name || ' version ' || app_version
    INTO   l_version
    FROM   sys.dba_applications
    WHERE  app_name = 'SALES_APP'
    AND    app_implicit = 'N';
    RETURN l_version;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RETURN 'SALES_APP version not found';
  END app_version;
END;
/


--------------------------------------------------------------------------------
-- 11. End Application Install (closes the capture window for version 1.0)
--------------------------------------------------------------------------------

ALTER PLUGGABLE DATABASE APPLICATION sales_app
END INSTALL;


--------------------------------------------------------------------------------
-- 12. Create and Sync the Application Seed
--------------------------------------------------------------------------------
-- Still connected to the Application Root.

ALTER SESSION SET CONTAINER = app_root;

SHOW CON_NAME;
SHOW USER;

-- The seed name is automatically derived: app_root$SEED.

CREATE PLUGGABLE DATABASE AS SEED
  ADMIN USER seed_admin IDENTIFIED BY "MyPassword_123";

ALTER PLUGGABLE DATABASE app_root$seed OPEN;

-- Sync the seed with the application so PDBs cloned from it inherit the
-- version 1.0 application definition.

ALTER SESSION SET CONTAINER = app_root$seed;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;


--------------------------------------------------------------------------------
-- 13. Create Application PDBs
--------------------------------------------------------------------------------
-- Because the current container is the Application Root and an Application
-- Seed exists, these new PDBs are cloned from the seed (no FROM clause needed).

ALTER SESSION SET CONTAINER = app_root;

SHOW CON_NAME;
SHOW USER;

CREATE PLUGGABLE DATABASE sales_pdb1
  ADMIN USER pdb_admin IDENTIFIED BY "MyPassword_123";

CREATE PLUGGABLE DATABASE sales_pdb2
  ADMIN USER pdb_admin IDENTIFIED BY "MyPassword_123";

ALTER PLUGGABLE DATABASE sales_pdb1 OPEN;
ALTER PLUGGABLE DATABASE sales_pdb2 OPEN;


--------------------------------------------------------------------------------
-- 14. Sync Application PDBs
--------------------------------------------------------------------------------
-- Connect to each Application PDB and synchronize it with the application
-- definition. SYNC replays the captured install statements against the PDB.

ALTER SESSION SET CONTAINER = sales_pdb1;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;

ALTER SESSION SET CONTAINER = sales_pdb2;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;

-- Validate sync status.

SELECT app_name,
       app_version,
       app_status
FROM   dba_applications
ORDER BY app_name;


--------------------------------------------------------------------------------
-- 15. Insert Tenant-Specific Data
--------------------------------------------------------------------------------

-- PDB1
ALTER SESSION SET CONTAINER = sales_pdb1;

INSERT INTO sales_app_user.product_catalog
  (product_name, category, list_price)
VALUES
  ('Laptop', 'Electronics', 1299.99);

INSERT INTO sales_app_user.customer_orders
  (customer_id, product_id, order_amount)
VALUES
  (1001, 1, 1299.99);

COMMIT;

-- PDB2
ALTER SESSION SET CONTAINER = sales_pdb2;

INSERT INTO sales_app_user.product_catalog
  (product_name, category, list_price)
VALUES
  ('Desk Chair', 'Office', 249.99);

INSERT INTO sales_app_user.customer_orders
  (customer_id, product_id, order_amount)
VALUES
  (2001, 1, 249.99);

COMMIT;


--------------------------------------------------------------------------------
-- 16. Query Local and Shared Data per PDB
--------------------------------------------------------------------------------
-- Local data (SHARING = METADATA) differs between PDBs.
-- Shared data (SHARING = DATA) is identical in both PDBs.

-- PDB1 - local rows
ALTER SESSION SET CONTAINER = sales_pdb1;

SELECT *
FROM   sales_app_user.customer_orders;

-- PDB2 - local rows
ALTER SESSION SET CONTAINER = sales_pdb2;

SELECT *
FROM   sales_app_user.customer_orders;

-- PDB1 - shared rows
ALTER SESSION SET CONTAINER = sales_pdb1;

SELECT *
FROM   sales_app_user.tax_codes;

-- PDB2 - shared rows
ALTER SESSION SET CONTAINER = sales_pdb2;

SELECT *
FROM   sales_app_user.tax_codes;


--------------------------------------------------------------------------------
-- 17. First Application Upgrade (1.0 -> 2.0)
--------------------------------------------------------------------------------
-- Opens a new capture window for version 2.0.

ALTER SESSION SET CONTAINER = app_root;

ALTER PLUGGABLE DATABASE APPLICATION sales_app
BEGIN UPGRADE '1.0' TO '2.0';

-- Add a new column to the tenant table.
ALTER TABLE sales_app_user.customer_orders
ADD order_status VARCHAR2(30) DEFAULT 'NEW';

-- Add an index to improve customer-based lookups.
CREATE INDEX sales_app_user.customer_orders_cust_ix
ON sales_app_user.customer_orders (customer_id);

-- Close the capture window.
ALTER PLUGGABLE DATABASE APPLICATION sales_app
END UPGRADE;


--------------------------------------------------------------------------------
-- 18. Sync Application PDBs to Version 2.0
--------------------------------------------------------------------------------

ALTER SESSION SET CONTAINER = sales_pdb1;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;

ALTER SESSION SET CONTAINER = sales_pdb2;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;


--------------------------------------------------------------------------------
-- 19. Validate the Upgrade
--------------------------------------------------------------------------------

ALTER SESSION SET CONTAINER = sales_pdb1;

SHOW CON_NAME;
SHOW USER;

-- Confirm the new column exists.
DESC sales_app_user.customer_orders;

-- Confirm the new index exists.
SELECT index_name,
       table_name,
       status
FROM   dba_indexes
WHERE  owner = 'SALES_APP_USER';

-- Confirm the application version via the shared utility package.
-- Expected output: SALES_APP version 2.0
SELECT sales_app_user.sales_util.app_version
FROM   dual;


--------------------------------------------------------------------------------
-- 20. Generate Post-Upgrade Tenant Data
--------------------------------------------------------------------------------
-- Creates very different data volumes between the two PDBs (1k vs 50k orders)
-- so the cross-container queries below have something interesting to aggregate.

ALTER SESSION SET CONTAINER = sales_pdb1;

BEGIN
  sales_app_user.demo_data_gen.generate_orders(1000);
END;
/

ALTER SESSION SET CONTAINER = sales_pdb2;

BEGIN
  sales_app_user.demo_data_gen.generate_orders(50000);
END;
/


--------------------------------------------------------------------------------
-- 21. Cross-Container Queries (run from the Application Root)
--------------------------------------------------------------------------------
-- The CONTAINERS() clause queries application common objects across every
-- open Application PDB in the container from a single session in the
-- Application Root.

ALTER SESSION SET CONTAINER = app_root;

-- All orders across PDBs.
SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       customer_id,
       order_amount,
       order_status
FROM   CONTAINERS(sales_app_user.customer_orders)
ORDER BY con_id, order_id;

-- Aggregated order activity per PDB and order status.
SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       order_status,
       COUNT(*)                    AS order_count,
       COUNT(DISTINCT customer_id) AS unique_customers,
       ROUND(SUM(order_amount), 2) AS total_order_amount,
       ROUND(AVG(order_amount), 2) AS avg_order_amount,
       ROUND(MIN(order_amount), 2) AS min_order_amount,
       ROUND(MAX(order_amount), 2) AS max_order_amount
FROM   CONTAINERS(sales_app_user.customer_orders)
GROUP BY con_id,
         con_id_to_con_name(con_id),
         order_status
ORDER BY con_id,
         order_status;

-- Parallel cross-container aggregation.
SELECT /*+ parallel(8) */
       con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       COUNT(*)                   AS order_count,
       ROUND(SUM(order_amount),2) AS total_sales
FROM   CONTAINERS(sales_app_user.customer_orders)
GROUP BY con_id,
         con_id_to_con_name(con_id)
ORDER BY con_id;

-- Optimized aggregation using a CTE before applying con_id_to_con_name.
WITH order_summary AS (
  SELECT con_id,
         order_status,
         COUNT(*)                    AS order_count,
         COUNT(DISTINCT customer_id) AS unique_customers,
         ROUND(SUM(order_amount), 2) AS total_order_amount,
         ROUND(AVG(order_amount), 2) AS avg_order_amount,
         ROUND(MIN(order_amount), 2) AS min_order_amount,
         ROUND(MAX(order_amount), 2) AS max_order_amount
  FROM   CONTAINERS(sales_app_user.customer_orders)
  GROUP BY con_id,
           order_status
)
SELECT con_id,
       con_id_to_con_name(con_id) AS pdb_name,
       order_status,
       order_count,
       unique_customers,
       total_order_amount,
       avg_order_amount,
       min_order_amount,
       max_order_amount
FROM   order_summary
ORDER BY con_id,
         order_status;


--------------------------------------------------------------------------------
-- 22. Second Application Upgrade (2.0 -> 3.0)
--------------------------------------------------------------------------------

ALTER SESSION SET CONTAINER = app_root;

ALTER PLUGGABLE DATABASE APPLICATION sales_app
BEGIN UPGRADE '2.0' TO '3.0';

-- Add a composite index for status/customer aggregation patterns.
CREATE INDEX sales_app_user.customer_orders_status_cust_ix
ON sales_app_user.customer_orders (order_status, customer_id);

ALTER PLUGGABLE DATABASE APPLICATION sales_app
END UPGRADE;


--------------------------------------------------------------------------------
-- 23. Sync Application PDBs to Version 3.0 and Validate Indexes
--------------------------------------------------------------------------------

-- PDB1
ALTER SESSION SET CONTAINER = sales_pdb1;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;

SELECT index_name,
       table_name,
       status
FROM   dba_indexes
WHERE  owner = 'SALES_APP_USER';

-- PDB2
ALTER SESSION SET CONTAINER = sales_pdb2;

ALTER PLUGGABLE DATABASE APPLICATION sales_app SYNC;

SELECT index_name,
       table_name,
       status
FROM   dba_indexes
WHERE  owner = 'SALES_APP_USER';


--------------------------------------------------------------------------------
-- 24. Inspect Application Metadata
--------------------------------------------------------------------------------

ALTER SESSION SET CONTAINER = app_root;

-- Registered applications and their current versions.
SELECT app_name,
       app_version,
       app_status
FROM   dba_applications
ORDER BY app_name;

-- All containers participating in the Application Container architecture.
SELECT con_id,
       name,
       open_mode,
       application_root
FROM   v$pdbs
ORDER BY con_id;


--==============================================================================
-- 25. CLEANUP  --  DESTRUCTIVE  --  RUN ONLY TO REMOVE THE DEMO ENVIRONMENT
--==============================================================================
-- The statements below close and drop the Application PDBs, then the
-- Application Seed, then the Application Root, in the required dependency
-- order. Once you run this section the demo environment is gone.
--==============================================================================

ALTER SESSION SET CONTAINER = CDB$ROOT;

-- Drop Application PDBs first.
ALTER PLUGGABLE DATABASE sales_pdb1 CLOSE IMMEDIATE;
DROP PLUGGABLE DATABASE sales_pdb1 INCLUDING DATAFILES;

ALTER PLUGGABLE DATABASE sales_pdb2 CLOSE IMMEDIATE;
DROP PLUGGABLE DATABASE sales_pdb2 INCLUDING DATAFILES;

-- Drop the Application Seed.
ALTER PLUGGABLE DATABASE app_root$seed CLOSE IMMEDIATE;
DROP PLUGGABLE DATABASE app_root$seed INCLUDING DATAFILES;

-- Finally, drop the Application Root.
-- The Application Root can only be dropped after all of its Application PDBs
-- and its Application Seed have been removed.
ALTER PLUGGABLE DATABASE app_root CLOSE IMMEDIATE;
DROP PLUGGABLE DATABASE app_root INCLUDING DATAFILES;

--==============================================================================
-- End of script
--==============================================================================
