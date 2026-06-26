# NOMAD OPTIMADE Translation Service Tests

This directory contains test suites validating the completion of PR #1 TODOs for the NOMAD OPTIMADE translation service.

## Test Suites

### 1. Query Translation (`test_query_translation.sh`)
Tests that all OPTIMADE filter operators correctly translate to Elasticsearch queries.

**Covers**:
- Basic equality operators (`=`, `!=`)
- Comparison operators (`<`, `>`, `<=`, `>=`)
- HAS operators (`HAS`, `HAS ALL`, `HAS ANY`)
- Boolean operators (`AND`, `OR`, `NOT`)
- String operators (`CONTAINS`, `STARTS`, `ENDS`)
- Property checks (`IS KNOWN`, `IS UNKNOWN`)
- LENGTH operator
- Provider-specific field queries (`_nomad_*`)
- Complex nested queries

**PR #1 TODO**: ✅ Query translation

### 2. Field Mapping (`test_field_mapping.sh`)
Tests bidirectional field mapping between OPTIMADE and NOMAD Elasticsearch schema.

**Covers**:
- Response field names (NOMAD → OPTIMADE)
- Response field filtering (`response_fields` parameter)
- Provider field mapping (`_nomad_` prefix)
- Info endpoint field definitions
- Query field mapping (OPTIMADE → Backend)
- Bidirectional mapping consistency

**PR #1 TODO**: ✅ Flat properties with different names → mapping

### 3. Pagination (run test_query_translation.sh with pagination params)
Tests pagination functionality and metadata.

**Covers**:
- Default pagination behavior
- Custom `page_limit` parameter
- `page_offset` parameter
- `links.next` generation
- `meta.more_data_available` field
- `meta.data_returned` field

**PR #1 TODO**: ✅ Pagination

### 4. Provider Properties (tested in test_field_mapping.sh)
Tests provider-specific field exposure and querying.

**Covers**:
- `_nomad_` prefix usage
- Provider field queries
- Info endpoint documentation
- Field type definitions

**PR #1 TODO**: ✅ Provider properties

### 5. Prefix (tested in test_field_mapping.sh)
Tests provider prefix configuration and usage.

**Covers**:
- Provider prefix in `/v1/info`
- Consistent prefix usage in fields
- Prefix registration verification

**PR #1 TODO**: ✅ Prefix

### 6. Represent Result (tested in test_field_mapping.sh)
Tests OPTIMADE JSON:API response formatting.

**Covers**:
- Required top-level fields (`meta`, `data`, `links`)
- Resource object structure (`type`, `id`, `attributes`)
- Meta field completeness
- JSON:API compliance

**PR #1 TODO**: ✅ Represent the result

## Running Tests

### Prerequisites

1. **Start NOMAD services**:
   ```bash
   cd /path/to/nomad-distro-schema
   docker compose up -d
   ```

2. **Verify Elasticsearch is running**:
   ```bash
   curl http://localhost:9200/_cluster/health
   ```

3. **Start OPTIMADE translation service**:
   ```bash
   cd packages/optimade-python-tools
   ./run.sh
   ```

4. **Verify service is running**:
   ```bash
   curl http://localhost:5000/v1/info
   ```

### Run All Tests

```bash
cd tests/nomad
chmod +x *.sh

# Run all tests
./test_query_translation.sh
./test_field_mapping.sh
```

### Run Individual Tests

```bash
# Query translation only
./test_query_translation.sh

# Field mapping only
./test_field_mapping.sh
```

## Test Output

Each test script outputs:
- ✓ PASSED for successful tests
- ✗ FAILED for failed tests with details
- Summary with pass/fail counts
- Exit code 0 if all passed, 1 if any failed

Example output:
```
=========================================
OPTIMADE Query Translation Tests
=========================================

1. Basic Equality Operators
----------------------------
Testing: Filter by single element... ✓ PASSED
Testing: Filter by formula... ✓ PASSED
Testing: Filter by nelements... ✓ PASSED

...

=========================================
Test Summary
=========================================
Passed: 25
Failed: 0

✓ All query translation tests passed!
```

## Troubleshooting

### Service Not Responding

```bash
# Check service is running
curl http://localhost:5000/v1/info

# Check logs
cd packages/optimade-python-tools
./run.sh
# Look for errors in output
```

### Elasticsearch Connection Errors

```bash
# Verify Elasticsearch is accessible
curl http://localhost:9200

# Check index exists
curl http://localhost:9200/nomad

# Verify data exists
curl "http://localhost:9200/nomad/_count"
```

### Field Mapping Errors

If field mapping tests fail:
1. Check `optimade_config.json` aliases match actual Elasticsearch fields
2. Verify with: `curl "http://localhost:9200/nomad/_search?size=1" | jq '.hits.hits[0]._source'`
3. Update aliases in config to match actual paths

### No Data Returned

If queries return empty results:
1. Verify NOMAD has processed entries
2. Check Elasticsearch index contains data
3. Verify field paths in config match data structure

## Next Steps

After tests pass:
1. Run OPTIMADE validator: `optimade-validator http://localhost:5000`
2. Perform load testing with larger datasets
3. Document any NOMAD-specific query patterns
4. Create production deployment configuration

## Additional Test Scripts (TODO)

Future test scripts to add:
- `test_pagination.sh` - Comprehensive pagination testing
- `test_provider_properties.sh` - Detailed provider field testing
- `test_prefix.sh` - Prefix registration verification
- `test_response_format.sh` - Deep JSON:API validation
- `test_performance.sh` - Query performance benchmarks
- `test_edge_cases.sh` - Boundary conditions and error cases

## References

- OPTIMADE Spec: https://www.optimade.org/
- PR #1: https://github.com/fekad/optimade-python-tools/pull/1
- NOMAD Documentation: https://nomad-lab.eu/prod/v1/docs/
- Architecture Documentation: See project Obsidian vault (if available) for detailed architecture notes
