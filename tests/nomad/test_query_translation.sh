#!/bin/bash
#
# Test Suite: Query Translation (PR #1 TODO)
# Tests OPTIMADE filter operators translate correctly through NOMAD's Graph API,
# via the `optimade_filter` query criterion (nomad.search._api_to_es_query).
#

BASE_URL="http://localhost:5000/v1"
FAILED=0
PASSED=0

echo "========================================="
echo "OPTIMADE Query Translation Tests"
echo "========================================="
echo ""

# Helper function to test a query
test_query() {
    local description="$1"
    local query="$2"
    local expected_status="${3:-200}"

    echo -n "Testing: $description... "

    # Build the request with --data-urlencode: filters contain spaces and
    # double quotes, which are not valid raw in an HTTP request line.
    local curl_args=()
    local param
    IFS='&' read -ra params <<< "$query"
    for param in "${params[@]}"; do
        curl_args+=(--data-urlencode "$param")
    done

    response=$(curl -sG -w "\n%{http_code}" "${curl_args[@]}" "$BASE_URL/structures" 2>/dev/null)
    http_code=$(echo "$response" | tail -n1)
    body=$(echo "$response" | sed '$d')

    if [ "$http_code" -eq "$expected_status" ]; then
        if [ "$expected_status" -ne 200 ]; then
            # Error responses (e.g. 501 for unsupported operators) don't have the
            # meta/data/links shape - just matching the status code is sufficient.
            echo "✓ PASSED"
            ((PASSED++))
            return 0
        fi
        # Check if response has required OPTIMADE fields
        if echo "$body" | jq -e '.meta and .data and .links' > /dev/null 2>&1; then
            echo "✓ PASSED"
            ((PASSED++))
            return 0
        else
            echo "✗ FAILED (missing required fields)"
            echo "$body" | jq '.'
            ((FAILED++))
            return 1
        fi
    else
        echo "✗ FAILED (HTTP $http_code, expected $expected_status)"
        echo "$body"
        ((FAILED++))
        return 1
    fi
}

echo "1. Basic Equality Operators"
echo "----------------------------"
test_query "Filter by single element" "filter=elements=\"Si\""
test_query "Filter by formula" "filter=chemical_formula_reduced=\"SiO2\""
test_query "Filter by nelements" "filter=nelements=2"
echo ""

echo "2. Comparison Operators"
echo "-----------------------"
test_query "Greater than" "filter=nelements>1"
test_query "Less than" "filter=nelements<5"
test_query "Greater than or equal" "filter=nelements>=2"
test_query "Less than or equal" "filter=nelements<=4"
test_query "Not equal" "filter=nelements!=1"
echo ""

echo "3. Range Queries (Combined Operators)"
echo "-------------------------------------"
test_query "Nelements between 2 and 4" "filter=nelements>1 AND nelements<5"
test_query "Nelements 2-4 inclusive" "filter=nelements>=2 AND nelements<=4"
echo ""

echo "4. HAS Operators"
echo "----------------"
test_query "HAS single element" "filter=elements HAS \"Si\""
test_query "HAS ALL multiple elements" "filter=elements HAS ALL \"Si\",\"O\""
test_query "HAS ANY multiple elements" "filter=elements HAS ANY \"C\",\"Si\",\"Ge\""
echo ""

echo "5. Boolean Operators (AND, OR, NOT)"
echo "------------------------------------"
test_query "AND operator" "filter=elements HAS \"Si\" AND nelements=1"
test_query "OR operator" "filter=elements HAS \"Si\" OR elements HAS \"Ge\""
test_query "Complex boolean" "filter=(elements HAS \"Si\" OR elements HAS \"Ge\") AND nelements=1"
test_query "NOT operator" "filter=NOT elements HAS \"Si\""
echo ""

echo "6. String Operators (unsupported by the NOMAD Graph API backend)"
echo "------------------------------------------------------------------"
# CONTAINS/STARTS/ENDS have no substring/prefix/suffix criterion in NOMAD's
# public search API, so NomadGraphTransformer raises NotImplementedError,
# surfaced as HTTP 501 per the OPTIMADE spec (optimade/server/exception_handlers.py).
test_query "CONTAINS operator" "filter=chemical_formula_reduced CONTAINS \"Si\"" 501
test_query "STARTS operator" "filter=chemical_formula_reduced STARTS \"Si\"" 501
test_query "ENDS operator" "filter=chemical_formula_reduced ENDS \"O2\"" 501
echo ""

echo "7. Property Checks (unsupported by the NOMAD Graph API backend)"
echo "-----------------------------------------------------------------"
# IS KNOWN/UNKNOWN have no exists-style criterion in NOMAD's public search API.
test_query "IS KNOWN" "filter=chemical_formula_reduced IS KNOWN" 501
test_query "IS UNKNOWN" "filter=chemical_formula_hill IS UNKNOWN" 501
echo ""

echo "8. LENGTH Operator"
echo "------------------"
# Note: OPTIMADE's grammar is property-first, i.e. "elements LENGTH = 2", not
# "LENGTH elements = 2" (confirmed via optimade.filterparser.LarkParser().parse()).
test_query "LENGTH of elements" "filter=elements LENGTH=2"
test_query "LENGTH with comparison" "filter=elements LENGTH>1"
echo ""

echo "9. Provider-Specific Fields"
echo "---------------------------"
# _nomad_band_gap was removed from provider_fields (bare "band_gap" is not a real
# NOMAD search quantity); an unknown field of our own provider prefix must be
# rejected with 400 per the OPTIMADE spec.
test_query "Unknown provider field rejected" "filter=_nomad_band_gap>2.0" 400
test_query "Provider field equality" "filter=_nomad_upload_id=\"test\"" 200
# entry_id is served as the standard OPTIMADE id (aliases: id -> entry_id),
# deliberately NOT duplicated as a _nomad_entry_id provider field.
test_query "id filter (aliased to entry_id)" "filter=id=\"test\"" 200
echo ""

echo "10. Mandatory-Query Fields"
echo "--------------------------"
test_query "last_modified comparison" "filter=last_modified>\"2020-01-01\""
test_query "elements_ratios HAS with operator" "filter=elements_ratios HAS >0.5"
# structure_features is served as a constant empty list; filters translate to
# match-all/match-none constants (see NomadGraphTransformer).
test_query "structure_features HAS" "filter=structure_features HAS \"disorder\""
test_query "structure_features LENGTH" "filter=structure_features LENGTH=0"
echo ""

echo "11. Complex Nested Queries"
echo "--------------------------"
test_query "Multi-condition query" "filter=elements HAS ALL \"Si\",\"O\" AND nelements=2 AND nperiodic_dimensions=3"
test_query "Deep boolean nesting" "filter=((elements HAS \"Si\" OR elements HAS \"Ge\") AND nelements<3) OR (elements HAS \"C\" AND nelements=1)"
echo ""

echo "========================================="
echo "Test Summary"
echo "========================================="
echo "Passed: $PASSED"
echo "Failed: $FAILED"
echo ""

if [ $FAILED -eq 0 ]; then
    echo "✓ All query translation tests passed!"
    exit 0
else
    echo "✗ Some tests failed. Check configuration and the NOMAD Graph API connection (nomad_base_url)."
    exit 1
fi
