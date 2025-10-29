#!/bin/bash
# fix-line-endings.sh - Convert all Windows line endings to Unix

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "=========================================="
echo "Fixing Windows Line Endings (CRLF → LF)"
echo "=========================================="
echo ""

# Function to convert file
fix_file() {
    local file=$1
    if [ -f "$file" ]; then
        # Check if file has CRLF
        if file "$file" | grep -q "CRLF"; then
            echo -e "${YELLOW}Fixing:${NC} $file"
            # Method 1: Using sed (works everywhere)
            sed -i 's/\r$//' "$file" 2>/dev/null || sed -i '' 's/\r$//' "$file"
            echo -e "${GREEN}✓ Fixed${NC}"
        else
            echo -e "${GREEN}✓ OK:${NC} $file (already Unix)"
        fi
    else
        echo -e "${RED}✗ Not found:${NC} $file"
    fi
}

# Fix all script files
echo "Fixing Python scripts..."
fix_file "scripts/spark_job.py"
fix_file "scripts/web_server.py"

echo ""
echo "Fixing shell scripts..."
fix_file "trigger-spark-job.sh"
fix_file "deploy-two-stage.sh"
fix_file "quick-error-check.sh"
fix_file "diagnose-job-failure.sh"
fix_file "fix-line-endings.sh"

echo ""
echo "Fixing Terraform files..."
fix_file "main.tf"
fix_file "variables.tf"
fix_file "outputs.tf"
fix_file "kubernetes/main.tf"

echo ""
echo "Fixing other files..."
fix_file "iam-policy.json"
fix_file ".gitattributes"

echo ""
echo "=========================================="
echo "Line Ending Fix Complete"
echo "=========================================="
echo ""

# Verify the main file
echo "Verification:"
if file scripts/spark_job.py | grep -q "CRLF"; then
    echo -e "${RED}✗ Still has CRLF!${NC}"
    echo ""
    echo "Manual fix required:"
    echo "  sed -i 's/\r$//' scripts/spark_job.py"
else
    echo -e "${GREEN}✓ spark_job.py is now Unix format${NC}"
fi

echo ""
echo "Next steps:"
echo "1. Update ConfigMap:"
echo "   cd kubernetes"
echo "   kubectl delete configmap spark-job-script -n spark-jobs"
echo "   terraform apply -auto-approve"
echo "   cd .."
echo ""
echo "2. Clean and retry job:"
echo "   kubectl delete jobs -n spark-jobs --all"
echo "   ./trigger-spark-job.sh"
echo ""