#!/bin/bash
# quick-error-check.sh - Get the actual error with one command

echo "=========================================="
echo "QUICK ERROR CHECK"
echo "=========================================="

# Get latest job
LATEST_JOB=$(kubectl get jobs -n spark-jobs --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1].metadata.name}' 2>/dev/null)

if [ -z "$LATEST_JOB" ]; then
    echo "❌ No jobs found"
    echo "Run: ./trigger-spark-job.sh"
    exit 1
fi

echo "Latest job: $LATEST_JOB"

# Get pod
POD_NAME=$(kubectl get pods -n spark-jobs -l job-name=$LATEST_JOB -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)

if [ -z "$POD_NAME" ]; then
    echo "❌ No pod found for job"
    kubectl describe job $LATEST_JOB -n spark-jobs | tail -20
    exit 1
fi

echo "Pod name: $POD_NAME"
echo ""

# Get pod status
echo "========== POD STATUS =========="
kubectl get pod $POD_NAME -n spark-jobs

echo ""
echo "========== POD LOGS (CURRENT) =========="
kubectl logs $POD_NAME -n spark-jobs 2>&1 | tail -100

echo ""
echo "========== POD LOGS (PREVIOUS) =========="
kubectl logs $POD_NAME -n spark-jobs --previous 2>&1 | tail -100

echo ""
echo "========== POD EVENTS =========="
kubectl describe pod $POD_NAME -n spark-jobs | grep -A 30 "Events:"

echo ""
echo "========== CHECKING CONFIGMAP =========="
if kubectl get configmap spark-job-script -n spark-jobs >/dev/null 2>&1; then
    echo "✓ ConfigMap exists"
    echo "Content preview:"
    kubectl get configmap spark-job-script -n spark-jobs -o yaml | grep -A 5 "spark_job.py"
else
    echo "❌ ConfigMap not found!"
fi

echo ""
echo "========== CHECKING SERVICEACCOUNT =========="
ROLE_ARN=$(kubectl get sa spark-sa -n spark-jobs -o jsonpath='{.metadata.annotations.eks\.amazonaws\.com/role-arn}' 2>/dev/null)
if [ -z "$ROLE_ARN" ]; then
    echo "❌ ServiceAccount has no IAM role!"
else
    echo "✓ IAM Role: $ROLE_ARN"
fi

echo ""
echo "=========================================="
echo "ANALYSIS COMPLETE"
echo "=========================================="
echo ""
echo "Look for these common errors above:"
echo "  - 'No such file' = ConfigMap not mounted"
echo "  - '403 Forbidden' = IAM permissions issue"  
echo "  - 'OOMKilled' or '137' = Out of memory"
echo "  - 'Connection refused' = Network/package download issue"
echo "  - 'timeout' = Job taking too long"
echo ""
echo "Save this output: ./quick-error-check.sh > error-analysis.txt"
echo ""