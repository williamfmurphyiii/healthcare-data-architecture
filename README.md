# Healthcare Insights Engine | Integrated Healthcare Data Architecture

## Overview

The Healthcare Insights Engine is an integrated healthcare information system developed as a collaborative undergraduate project for Big Data for AI and Analytics at the University of South Florida.

Built using Oracle Database 26ai, the system combines relational database architecture, dimensional modeling, analytical processing, and JSON Relational Duality Views to demonstrate how healthcare organizations can integrate structured and semi-structured data to support clinical and operational decision-making.

The project utilizes synthetic healthcare data and serves as a proof of concept rather than a production healthcare information system.

## Project Objectives

- Design a normalized relational database for healthcare records.
- Implement transactional processing and data integrity constraints.
- Develop a dimensional data warehouse for analytical reporting.
- Implement OLAP cubes and multidimensional analytical queries.
- Integrate structured and semi-structured healthcare information.
- Demonstrate bidirectional updates through JSON Relational Duality Views.
- Explore clinical and operational healthcare business use cases.

## Technologies

| Technology | Application |
| --- | --- |
| Oracle Database 26ai | Database management and analytical processing |
| Oracle FreeSQL | Database development and testing environment |
| SQL | Database implementation and analytical queries |
| PL/SQL | Synthetic data generation and transaction processing |
| JSON | Semi-structured healthcare information |
| JSON Relational Duality Views | Relational and document-based data integration |
| OLTP | Transactional healthcare data management |
| OLAP | Multidimensional healthcare analytics |
| ETL | Population of the analytical data warehouse |

## System Architecture

The system consists of three primary data architecture components: a relational OLTP database, an analytical OLAP data warehouse, and a JSON document layer.

```mermaid
flowchart TD
    A[Synthetic Healthcare Data] --> B[Relational OLTP Database]
    B --> C[ETL Processes]
    C --> D[OLAP Star Schema]
    D --> E[Analytical Views and Cubes]
    B --> F[JSON Relational Duality Views]
    E --> G[Healthcare Analytics]
    F --> H[Integrated Patient Documents]
    G --> I[Healthcare Business Use Cases]
    H --> I
```

## 1. Relational Database - OLTP

The transactional database consists of ten relational tables designed to manage healthcare information while maintaining data integrity and consistency.

The database stores information relating to:

- Patients
- Healthcare providers
- Patient encounters
- Diagnoses
- Treatments
- Medications
- Patient medical histories and lifestyle information

Primary keys, foreign keys, unique constraints, check constraints, indexes, and referential integrity rules were implemented to maintain data quality.

The database is populated with 944 synthetic records, including 100 synthetic patient records.

Transaction demonstrations illustrate database operations, constraint enforcement, and data integrity validation.

## 2. Data Warehouse and OLAP

A physical star schema was developed to support multidimensional healthcare analytics.

### Fact Tables

| Table | Purpose |
| --- | --- |
| `dw_fact_encounters` | Encounter-level operational and financial measures |
| `dw_fact_treatments` | Treatment-level analytical information |

### Dimension Tables

| Table | Purpose |
| --- | --- |
| `dw_dim_time` | Calendar and seasonal analysis |
| `dw_dim_patient` | Patient demographics and characteristics |
| `dw_dim_provider` | Healthcare provider analysis |
| `dw_dim_diagnosis` | Diagnosis classification and analysis |
| `dw_dim_encounter_type` | Encounter categorization |
| `dw_dim_treatment` | Treatment categorization |

Data is transferred from the transactional database into the analytical warehouse through SQL-based ETL operations.

The OLAP implementation utilizes Oracle Analytic Views, dimensional hierarchies, materialized views, and SQL aggregation techniques such as `ROLLUP`, `CUBE`, and `PIVOT`.

Analytical measures include:

- Encounter counts
- Average encounter costs
- Total healthcare costs
- Encounter duration
- Cost per minute
- Year-over-year changes
- Seasonal diagnosis patterns
- Provider performance

The analytical query script contains 15 queries demonstrating healthcare reporting, multidimensional aggregation, and analytical operations.

## 3. JSON Relational Duality Views

The JSON component integrates relational healthcare records with document-based representations of patient information.

Oracle JSON Relational Duality Views allow relational data to be accessed through JSON documents without requiring an independent document database.

Three duality views were implemented.

| View | Purpose |
| --- | --- |
| `hie_profile_dv` | Exposes patient medical history and lifestyle information as JSON documents |
| `hie_encounter_dv` | Represents encounter information as structured JSON documents |
| `hie_patient_encounter_dv` | Integrates encounter, patient, and patient profile information into nested JSON documents |

The implementation demonstrates:

- Relational-to-JSON data mapping
- Nested JSON document structures
- JSON serialization and extraction
- JSON document transformations
- Updatable JSON Relational Duality Views
- Integration of structured and semi-structured healthcare information

Oracle functions such as `JSON_SERIALIZE`, `JSON_VALUE`, and `JSON_TRANSFORM` are utilized to retrieve, manipulate, and validate JSON documents.

Update demonstrations illustrate how changes made through JSON documents can be reflected in the underlying relational database.

## 4. Healthcare Business Use Cases

The project explores the application of integrated healthcare data architecture to clinical and operational decision-making.

Potential applications include:

### Clinical Decision Support

- Accessing consolidated patient information
- Reviewing patient medical histories
- Investigating diagnosis and treatment patterns
- Supporting patient-level analytical insights

### Operational and Financial Analytics

- Evaluating healthcare resource utilization
- Analyzing encounter costs and durations
- Identifying seasonal patterns in diagnoses
- Comparing healthcare provider performance
- Investigating treatment and operational trends

These use cases demonstrate how an integrated database architecture can support multiple analytical requirements within a healthcare organization.

## Repository Structure

| Directory | Contents |
| --- | --- |
| [`sql/`](sql/) | Database implementation, data generation, analytical queries, and JSON duality scripts |
| [`documentation/`](documentation/) | Supporting project documentation |
| [`images/`](images/) | Project diagrams and visual materials |
| `README.md` | Project overview and technical documentation |

### SQL Scripts

| Script | Description |
| --- | --- |
| `01_schema_oltp.sql` | Creates the relational transactional database |
| `02_seed_data.sql` | Populates the database with synthetic healthcare records |
| `05_oltp_transactions.sql` | Demonstrates transactional operations and data integrity |
| `06_olap_star_schema.sql` | Creates and populates the dimensional data warehouse |
| `07_olap_cubes.sql` | Implements analytical views, cubes, hierarchies, and calculated measures |
| `08_olap_queries.sql` | Contains multidimensional healthcare analytical queries |
| `09_json_duality.sql` | Implements JSON Relational Duality Views and document operations |
| `setup_core.sql` | Combines the core relational, warehouse, and JSON implementations |

## Installation and Execution

### Requirements

- Oracle Database 26ai or a compatible Oracle environment supporting JSON Relational Duality Views
- Access to a SQL execution environment, such as Oracle FreeSQL
- Database permissions sufficient to create tables, views, and analytical objects

### Recommended Execution Order

Execute the SQL scripts in the following order:

1. `01_schema_oltp.sql`
2. `02_seed_data.sql`
3. `06_olap_star_schema.sql`
4. `07_olap_cubes.sql`
5. `08_olap_queries.sql`
6. `09_json_duality.sql`

The `05_oltp_transactions.sql` script contains optional transaction and data integrity demonstrations. It should be executed after the relational schema and seed data have been initialized, following its internal instructions.

The `setup_core.sql` script provides an alternative method for initializing the core system. It does not replace every analytical and demonstration script.

Do not execute the unified setup script in addition to the equivalent individual initialization scripts without first resetting the database environment.

## Project Scope

| Component | Quantity |
| --- | ---: |
| Relational OLTP tables | 10 |
| Synthetic OLTP records | 944 |
| Synthetic patients | 100 |
| Fact tables | 2 |
| Dimension tables | 6 |
| JSON Relational Duality Views | 3 |
| Dedicated OLAP analytical queries | 15 |
| Project team members | 5 |

## Individual Contributions

This project was developed collaboratively by a five-person team, with responsibilities divided across relational database development, OLAP and dimensional modeling, JSON implementation, and healthcare business use cases.

My primary responsibility was the design, implementation, testing, and documentation of the JSON Relational Duality View component.

My individual contributions included:

- Developing three JSON Relational Duality Views using Oracle 26ai.
- Integrating patient profiles and encounter records into JSON document representations.
- Developing nested JSON structures combining information from multiple relational tables.
- Implementing and demonstrating document-based update operations.
- Utilizing Oracle JSON functions to retrieve, transform, and validate healthcare information.
- Contributing to the technical presentation and supporting documentation.
- Writing the JSON-related literature review, methodology, and findings sections of the final project report.

The remaining system components were developed collaboratively by the project team.

## Skills Demonstrated

### Database and Data Engineering

- SQL
- Oracle Database
- Relational Database Design
- Data Modeling
- Data Warehousing
- Data Integration
- ETL
- JSON
- Database Management

### Data Analytics

- Business Intelligence
- Healthcare Analytics
- Multidimensional Data Analysis
- Data Validation
- Performance Reporting
- Analytical Query Development

### Professional Competencies

- Technical Documentation
- Technical Writing
- Academic Research
- Teamwork
- Communication
- Problem Solving

## Project Limitations

The system was developed as an educational proof of concept using synthetic healthcare data.

It has not been validated for production healthcare environments, clinical decision-making, regulatory compliance, or enterprise-scale performance.

The analytical findings demonstrate the capabilities of the architecture and should not be interpreted as conclusions about real patients or healthcare organizations.

## Potential Future Enhancements

- Integration with larger healthcare datasets
- Automated ETL pipelines
- Expansion of clinical and operational dashboards
- Predictive healthcare analytics
- Role-based access control
- Database performance optimization
- Integration with healthcare interoperability standards

## Academic Context

- **Institution:** University of South Florida
- **College:** Muma College of Business
- **Course:** ISM 4545 - Big Data for AI and Analytics
- **Semester:** Fall 2026
- **Project:** Healthcare Insights Engine

## Data Privacy

All healthcare records used in this project are synthetic and were generated for educational purposes. No real patient records or protected health information are included in the synthetic database.
