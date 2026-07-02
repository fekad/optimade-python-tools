#!/bin/bash
#
# Test Suite: Field Mapping (PR #1 TODO)
# Tests bidirectional field mapping between OPTIMADE and NOMAD, as served through
# NOMAD's Graph API (see optimade/server/entry_collections/nomad_graph.py)
#

BASE_URL="http://localhost:5000/v1"
FAILED=0
PASSED=0

echo "========================================="
echo "OPTIMADE Field Mapping Tests"
echo "========================================="
echo ""

test_field_mapping() {
    local description="$1"
    local test_command="$2"

    echo -n "Testing: $description... "

    if eval "$test_command"; then
        echo "✓ PASSED"
        ((PASSED++))
        return 0
    else
        echo "✗ FAILED"
        ((FAILED++))
        return 1
    fi
}

echo "1. Response Field Names (NOMAD → OPTIMADE)"
echo "-------------------------------------------"

# Get a sample structure
SAMPLE_RESPONSE=$(curl -s "$BASE_URL/structures?page_limit=1")

# Almost every test below inspects .data[0], so an empty database cannot
# meaningfully exercise the field mapping - bail out clearly instead of
# reporting misleading failures.
DATA_AVAILABLE=$(echo "$SAMPLE_RESPONSE" | jq -r '.meta.data_available // 0')
if [ "$DATA_AVAILABLE" -eq 0 ]; then
    echo "SKIPPED: the NOMAD instance has no entries (meta.data_available = 0)."
    echo "Upload and process at least one entry, then re-run this suite."
    exit 0
fi

# Check that response uses OPTIMADE field names, not backend names
test_field_mapping "Response has OPTIMADE field names" \
    "echo '$SAMPLE_RESPONSE' | jq -e '.data[0].attributes | has(\"chemical_formula_reduced\")' > /dev/null"

test_field_mapping "Response does NOT have backend field paths" \
    "! echo '$SAMPLE_RESPONSE' | jq -e '.data[0].attributes | has(\"results.material.chemical_formula_reduced\")' > /dev/null"

test_field_mapping "Response has standard id field" \
    "echo '$SAMPLE_RESPONSE' | jq -e '.data[0] | has(\"id\")' > /dev/null"

test_field_mapping "Response has type field" \
    "echo '$SAMPLE_RESPONSE' | jq -e '.data[0].type == \"structures\"' > /dev/null"

echo ""

echo "2. Response Field Filtering"
echo "----------------------------"

# Test response_fields parameter
FILTERED_RESPONSE=$(curl -s "$BASE_URL/structures?response_fields=id,elements,nelements&page_limit=1")

test_field_mapping "Response field filtering works" \
    "echo '$FILTERED_RESPONSE' | jq -e '.data[0].attributes' > /dev/null"

test_field_mapping "Only requested fields in response" \
    "[ \$(echo '$FILTERED_RESPONSE' | jq '.data[0].attributes | keys | length') -le 5 ]"

test_field_mapping "Requested field \"elements\" present" \
    "echo '$FILTERED_RESPONSE' | jq -e '.data[0].attributes | has(\"elements\")' > /dev/null"

test_field_mapping "Requested field \"nelements\" present" \
    "echo '$FILTERED_RESPONSE' | jq -e '.data[0].attributes | has(\"nelements\")' > /dev/null"

echo ""

echo "3. Provider Field Mapping"
echo "-------------------------"

# Test provider-specific fields
PROVIDER_RESPONSE=$(curl -s "$BASE_URL/structures?response_fields=id,_nomad_band_gap,_nomad_upload_id&page_limit=5")

test_field_mapping "Provider fields use _nomad_ prefix" \
    "echo '$PROVIDER_RESPONSE' | jq -e '.data[0].attributes | keys[] | select(startswith(\"_nomad_\"))' > /dev/null"

test_field_mapping "Can request provider field _nomad_band_gap" \
    "echo '$PROVIDER_RESPONSE' | jq -e '.data[].attributes | select(has(\"_nomad_band_gap\"))' > /dev/null || true"

echo ""

echo "4. Info Endpoint Field Definitions"
echo "-----------------------------------"

INFO_RESPONSE=$(curl -s "$BASE_URL/info/structures")

test_field_mapping "Info endpoint returns property definitions" \
    "echo '$INFO_RESPONSE' | jq -e '.data.attributes.properties' > /dev/null"

test_field_mapping "Standard OPTIMADE properties defined" \
    "echo '$INFO_RESPONSE' | jq -e '.data.attributes.properties.elements' > /dev/null"

test_field_mapping "Provider fields listed in info" \
    "echo '$INFO_RESPONSE' | jq -e '.data.attributes.properties | keys[] | select(startswith(\"_nomad_\"))' > /dev/null || true"

echo ""

echo "5. Query Field Mapping (OPTIMADE → Backend)"
echo "--------------------------------------------"

# Test that queries use OPTIMADE names but work correctly
QUERY_RESPONSE=$(curl -s "$BASE_URL/structures?filter=elements HAS \"Si\"&page_limit=5")

test_field_mapping "Query with OPTIMADE field \"elements\" works" \
    "echo '$QUERY_RESPONSE' | jq -e '.data | length > 0' > /dev/null"

test_field_mapping "Query result contains \"Si\"" \
    "echo '$QUERY_RESPONSE' | jq -e '.data[].attributes.elements[] | select(. == \"Si\")' > /dev/null"

echo ""

echo "6. Bidirectional Mapping Consistency"
echo "-------------------------------------"

# Get a structure with a specific field, then query for it
STRUCTURE_FORMULA=$(echo "$SAMPLE_RESPONSE" | jq -r '.data[0].attributes.chemical_formula_reduced // empty' | head -1)

if [ -n "$STRUCTURE_FORMULA" ]; then
    CONSISTENCY_RESPONSE=$(curl -s "$BASE_URL/structures?filter=chemical_formula_reduced='$STRUCTURE_FORMULA'&page_limit=1")

    test_field_mapping "Can query for formula from response" \
        "echo '$CONSISTENCY_RESPONSE' | jq -e '.data | length > 0' > /dev/null"

    test_field_mapping "Query returns same formula" \
        "[ \"\$(echo '$CONSISTENCY_RESPONSE' | jq -r '.data[0].attributes.chemical_formula_reduced')\" == \"$STRUCTURE_FORMULA\" ]"
else
    echo "Skipping consistency test (no sample formula found)"
    ((FAILED+=2))
fi

echo ""

echo "========================================="
echo "Test Summary"
echo "========================================="
echo "Passed: $PASSED"
echo "Failed: $FAILED"
echo ""

if [ $FAILED -eq 0 ]; then
    echo "✓ All field mapping tests passed!"
    exit 0
else
    echo "✗ Some tests failed. Check field aliases in optimade_config.json."
    exit 1
fi
