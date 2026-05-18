# multitenant_examples

Examples, scripts, and demonstrations for working with Oracle Database 26ai Multitenant architecture, including Container Databases (CDBs), Pluggable Databases (PDBs), Application Containers, and cross-container operations.

This repository contains practical Oracle SQL, PL/SQL, and administration examples designed to demonstrate modern multi-tenant database architecture patterns using Oracle Database 26ai.

## Overview

Oracle Multitenant enables consolidation, isolation, scalability, and simplified lifecycle management by allowing multiple pluggable databases (PDBs) to operate inside a single container database (CDB).

These examples explore:

* Oracle Multitenant architecture
* Pluggable database management
* Application Containers
* Shared application objects
* Cross-PDB querying
* Resource isolation
* Tenant provisioning
* Application patching and upgrades
* Performance and operational considerations

The scripts are intended for:

* Oracle DBAs
* Solution architects
* Platform engineers
* Application developers
* Oracle Multitenant learners
* Database modernization teams

---

# Oracle Multitenant Architecture

## Container Database (CDB)

A Container Database (CDB) is the top-level Oracle database container that holds:

* Root container (`CDB$ROOT`)
* Seed database (`PDB$SEED`)
* One or more Pluggable Databases (PDBs)

Example:

```sql
SHOW CON_NAME;
```

```sql
SELECT name, cdb FROM v$database;
```

---

## Pluggable Databases (PDBs)

PDBs provide isolated database environments within a shared Oracle instance.

Typical operations include:

```sql
SHOW PDBS;
```

```sql
ALTER PLUGGABLE DATABASE pdb1 OPEN;
```

```sql
ALTER SESSION SET CONTAINER = pdb1;
```

---

## Application Containers

Oracle Application Containers allow applications to be centrally managed while supporting tenant-specific PDBs.

Components include:

* Application Root
* Application Seed
* Application PDBs

Example:

```sql
CREATE PLUGGABLE DATABASE app_root
  AS APPLICATION CONTAINER;
```

Application Containers support:

* Shared application metadata
* Shared application data
* Centralized patching
* Application versioning
* Tenant cloning
* Simplified SaaS architectures

---

# Repository Goals

This repository provides:

* Oracle Multitenant examples
* Application Container demonstrations
* Cross-PDB query examples
* Operational administration scripts
* Performance examples
* Multi-tenant SaaS design patterns
* Tenant provisioning workflows
* Educational demonstrations for Oracle Database 26ai

---

# Example Topics

The repository may include examples covering:

## Core Multitenant

* Creating and managing PDBs
* Opening and closing PDBs
* Cloning PDBs
* Refreshable PDBs
* Unplug/plug workflows

## Application Containers

* Creating Application Roots
* Creating Application Seeds
* Installing applications
* Application upgrades
* Shared objects
* Metadata-linked tables
* Data-linked tables
* Extended data links

## Cross-Container Operations

Using the `CONTAINERS()` clause:

```sql
SELECT *
FROM CONTAINERS(myapp.orders);
```

Cross-PDB reporting examples:

```sql
SELECT con_id,
       con_id_to_con_name(con_id) pdb_name,
       COUNT(*)
FROM CONTAINERS(myapp.customer_orders)
GROUP BY con_id;
```

## Performance & Administration

* Statistics gathering
* Parallel query examples
* Partitioning examples
* Resource management
* Storage management
* Compression examples
* ILM policies
* Heat Map examples

## SaaS Design Patterns

* Shared application deployment
* Tenant onboarding
* Tenant isolation
* Centralized upgrades
* Operational scalability

---

# Requirements

## Software

* Oracle Database 26ai
* SQLcl or SQL*Plus
* Oracle Client tools (optional)

## Recommended Environment

* Oracle Linux
* Podman or Docker
* Oracle Free / Oracle AI Database environments

---

# Example Use Cases

## SaaS Platforms

Demonstrate how Oracle Multitenant supports:

* Multi-tenant SaaS architectures
* Shared applications
* Tenant lifecycle management
* Centralized upgrades

## Database Consolidation

Examples for:

* Reducing infrastructure footprint
* Managing many databases efficiently
* Simplifying patching and upgrades

## Modernization Projects

Useful for understanding:

* Multi-tenant application deployment
* Cloud-ready database architectures
* Oracle Database modernization patterns

---

# Design Considerations

| Area         | Considerations                    |
| ------------ | --------------------------------- |
| Isolation    | PDB-level tenant separation       |
| Scalability  | Efficient consolidation           |
| Operations   | Centralized patching and upgrades |
| Performance  | Shared vs isolated resources      |
| Security     | PDB isolation and privileges      |
| Availability | Cloning, refresh, relocation      |

---

# Recommended Best Practices

* Use Application Containers for SaaS-style deployments
* Separate application and tenant data appropriately
* Use the `CONTAINERS()` clause carefully for cross-PDB operations
* Standardize provisioning workflows
* Monitor PDB resource utilization
* Automate application patching and upgrades
* Leverage Oracle 26ai performance and automation capabilities

---

# Related Oracle Features

This repository may also demonstrate related Oracle Database 26ai capabilities:

* Oracle Multitenant
* Application Containers
* JSON Relational Duality Views
* Oracle Database API for MongoDB
* Automatic Indexing
* Hybrid Columnar Compression
* Heat Map & ILM
* Partitioning
* In-Memory features

---

# Additional Resources

* Oracle Database 26ai Documentation
  [https://docs.oracle.com/en/database/oracle/oracle-database/26/](https://docs.oracle.com/en/database/oracle/oracle-database/26/)

* Oracle Multitenant Documentation
  [https://docs.oracle.com/en/database/oracle/oracle-database/26/multi/](https://docs.oracle.com/en/database/oracle/oracle-database/26/multi/)

* OraMatt GitHub Profile
  [https://github.com/oramatt](https://github.com/oramatt)

* OraMatt Blog
  [https://oramatt.com](https://oramatt.com)

---

# License

This repository is provided for educational and demonstration purposes.

Please review the repository license for usage details.
