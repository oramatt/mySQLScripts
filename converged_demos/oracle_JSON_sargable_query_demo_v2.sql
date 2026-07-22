/*
  File: oracle_JSON_sargable_query_demo.sql

  Purpose:
    Demonstrate SARGable and non-SARGable access to an employee identifier
    stored inside JSON documents in an Oracle JSON collection table.
    The objective is to demostrate the implemenation of a single index 
    that supports both access from SQL based tools like SQLcl, SQL*Plus, SQL Developer, etc...
    and MongoDB tools like mongosh, MongoDB Compass and Studio 3T.

  Requirements:
    Oracle Database 23ai or Oracle AI Database 26ai, where
    CREATE JSON COLLECTION TABLE is supported.

  Run with SQLcl or SQL*Plus while connected to a disposable test schema:

      SQL> @oracle_JSON_sargable_query_demo.sql

  The script creates 100,000 JSON employee documents and a function-based
  B-tree index on the numeric $.empID field. It demonstrates access through:

    - SQL/JSON function syntax
    - JSON dot notation
    - A relational view over JSON
    - Oracle Database API for MongoDB examples for mongosh
*/

SET ECHO ON
SET FEEDBACK ON
SET PAGESIZE 100
SET LINESIZE 220
SET LONG 10000
SET SERVEROUTPUT ON

PROMPT ================================================================
PROMPT Creating EMPLOYEES as an Oracle JSON collection table
PROMPT ================================================================

/*
  A JSON collection table exposes one JSON-type object column named DATA.
  Each DATA value is one employee document. The documents use this shape:

  {
    "_id"        : 50000,
    "empID"      : 50000,
    "fname"      : "FirstName50000",
    "lname"      : "LastName50000",
    "salary"     : 97500.25,
    "commission" : 4200.50
  }

  The document identifier field _id uniquely identifies each document. EMPID
  is the business field used by the SARGability examples.
*/
CREATE JSON COLLECTION TABLE employees;

PROMPT ================================================================
PROMPT Loading 100,000 employee documents into the DATA column
PROMPT ================================================================

/*
  JSON_OBJECT(... RETURNING JSON) creates native binary JSON values.
  ABSENT ON NULL omits commission when an employee has no commission,
  illustrating that collection documents can have a flexible shape.
*/
INSERT INTO employees (data)
SELECT JSON_OBJECT(
           KEY '_id'        VALUE LEVEL,
           KEY 'empID'      VALUE LEVEL,
           KEY 'fname'      VALUE 'FirstName' || LEVEL,
           KEY 'lname'      VALUE 'LastName'  || LEVEL,
           KEY 'salary'     VALUE ROUND(DBMS_RANDOM.VALUE(40000, 150000), 2),
           KEY 'commission' VALUE CASE
                                      WHEN MOD(LEVEL, 4) = 0
                                      THEN ROUND(DBMS_RANDOM.VALUE(1000, 15000), 2)
                                  END
           ABSENT ON NULL
           RETURNING JSON
       )
FROM dual
CONNECT BY LEVEL <= 100000;

COMMIT;

PROMPT ================================================================
PROMPT Creating an index on the numeric JSON field $.empID
PROMPT ================================================================

/*
  The index stores the numeric result of JSON_VALUE for each $.empID field.

  RETURNING NUMBER is important: the index expression and SARGable query must
  use matching SQL data types and JSON paths for reliable index matching.

  ERROR ON ERROR also enforces that indexed empID values are scalar numbers.
*/
CREATE INDEX employees_empid_idx
    ON employees (
        JSON_VALUE(data, '$.empID' RETURNING NUMBER ERROR ON ERROR)
    );

/* Give the cost-based optimizer current table and index statistics. */
BEGIN
    DBMS_STATS.GATHER_TABLE_STATS(
        ownname => USER,
        tabname => 'EMPLOYEES',
        cascade => TRUE
    );
END;
/

PROMPT ================================================================
PROMPT Displaying one example JSON employee document
PROMPT ================================================================

SELECT JSON_SERIALIZE(data RETURNING CLOB PRETTY) AS employee_document
FROM employees
WHERE JSON_VALUE(data, '$.empID' RETURNING NUMBER ERROR ON ERROR) = 50000;

PROMPT ================================================================
PROMPT Query 1A: SARGable SQL/JSON expression
PROMPT Expected: INDEX RANGE SCAN on EMPLOYEES_EMPID_IDX
PROMPT ================================================================

/*
  The JSON path, RETURNING type, and expression match the index definition.
  Oracle can search the index directly for numeric empID value 50000.
*/
SELECT /*+ GATHER_PLAN_STATISTICS */
       data
FROM employees
WHERE JSON_VALUE(data, '$.empID' RETURNING NUMBER ERROR ON ERROR) = 50000;

SELECT *
FROM TABLE(
    DBMS_XPLAN.DISPLAY_CURSOR(
        NULL,
        NULL,
        'ALLSTATS LAST PREDICATE'
    )
);

PROMPT ================================================================
PROMPT Query 1B: SARGable JSON dot notation
PROMPT ================================================================

/*
  The number() item method gives empID a numeric SQL type. JSON field names
  are case-sensitive, so the field is written exactly as empID.
*/
SELECT *
FROM employees e
WHERE e.data.empID.number() = 50000;

PROMPT ================================================================
PROMPT Querying by the document _id field
PROMPT ================================================================

/*
  Query the public JSON _id field rather than the collection's internal RESID.
  Quoting "_id" preserves the JSON field name exactly.
*/
SELECT
    e.data.empID.number() AS empID,
    e.data
FROM employees e
WHERE e.data."_id".number() = 119;

PROMPT ================================================================
PROMPT Creating a reusable relational view over the JSON documents
PROMPT ================================================================

CREATE OR REPLACE VIEW employees_v AS
SELECT
    e.data.empID.number() as empID,
    e.data.fname.string() as fname,
    e.data.lname.string() as lname,
    e.data.salary.number() as salary,
    e.data.commission.number() as commission,
    e.data as rawjson
FROM employees e;

/*
  The optimizer can merge this view and use EMPLOYEES_EMPID_IDX because the
  view's EMPID expression matches the indexed expression.
*/
SELECT /*+ GATHER_PLAN_STATISTICS */
       *
FROM employees_v
WHERE empID = 50000;

SELECT *
FROM TABLE(
    DBMS_XPLAN.DISPLAY_CURSOR(
        NULL,
        NULL,
        'ALLSTATS LAST PREDICATE'
    )
);

/*
  SARGable Oracle Database API for MongoDB equivalents:

    db.employees.findOne({ empID: 50000 });

    db.employees
      .explain('executionStats')
      .find({ empID: 50000 });

  The MongoDB database name must map to the Oracle schema that owns EMPLOYEES.
  See oracle_mongosh_employees_demo.js for a complete runnable example.
*/

PROMPT ================================================================
PROMPT Query 2A: Non-SARGable SQL/JSON expression
PROMPT Expected: TABLE ACCESS FULL on EMPLOYEES
PROMPT ================================================================

/*
  This query returns the same employee document for the integer sample data.
  But TO_CHAR transforms the numeric JSON_VALUE result before comparison.
  EMPLOYEES_EMPID_IDX contains NUMBER results, not these character results,
  so it cannot provide a direct search key for this predicate.
*/
SELECT /*+ GATHER_PLAN_STATISTICS */
       data
FROM employees
WHERE TO_CHAR(
          JSON_VALUE(data, '$.empID' RETURNING NUMBER ERROR ON ERROR),
          'TM9',
          'NLS_NUMERIC_CHARACTERS=''.,'''
      ) = '50000';

SELECT *
FROM TABLE(
    DBMS_XPLAN.DISPLAY_CURSOR(
        NULL,
        NULL,
        'ALLSTATS LAST PREDICATE'
    )
);

PROMPT ================================================================
PROMPT Query 2B: Non-SARGable JSON dot notation
PROMPT ================================================================

SELECT *
FROM employees e
WHERE TO_CHAR(e.data.empID.number()) = '50000';

/*
  Non-SARGable Oracle Database API for MongoDB equivalent:

    db.employees.findOne({
      $expr: {
        $eq: [
          { $toString: '$empID' },
          '50000'
        ]
      }
    });

  Plan comparison form:

    db.employees
      .explain('executionStats')
      .find({
        $expr: {
          $eq: [
            { $toString: '$empID' },
            '50000'
          ]
        }
      });
*/


PROMPT ================================================================
PROMPT Cleaning up objects from an earlier run
PROMPT ================================================================

BEGIN
    EXECUTE IMMEDIATE 'DROP TABLE employees PURGE';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -942 THEN  -- ORA-00942: table or view does not exist
            RAISE;
        END IF;
END;
/


PROMPT ================================================================
PROMPT Summary
PROMPT ================================================================
PROMPT SARGable: JSON_VALUE(data, '$.empID' RETURNING NUMBER ...) = 50000
PROMPT Non-SARGable: TO_CHAR(JSON_VALUE(data, '$.empID' ...)) = '50000'
PROMPT Both predicates locate the employee document with empID 50000.
PROMPT ================================================================

/*
  Important distinction:

  JSON_VALUE itself is not what makes the first query non-SARGable. It is the
  expression indexed by EMPLOYEES_EMPID_IDX. The second query becomes
  non-SARGable relative to that index because it adds TO_CHAR around the
  indexed numeric result.

  A separate function-based index on the complete TO_CHAR(JSON_VALUE(...))
  expression could support Query 2. It is intentionally not created here.
*/

