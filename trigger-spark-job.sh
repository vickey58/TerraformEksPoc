#!/bin/bash
    
NAMESPACE="spark-jobs"
CRONJOB="spark-csv-processor"
JOB_NAME="$CRONJOB-$(date +%s)"
    
echo "=========================================="
echo "🚀 Triggering Spark Job"
echo "=========================================="
echo "Time: $(date)"
echo "Cluster: spark-cluster"
echo "Namespace: $NAMESPACE"
echo "Job: $JOB_NAME"
echo ""
    
kubectl create job $JOB_NAME \
  --from=cronjob/$CRONJOB \
  -n $NAMESPACE
    
echo ""
echo "✅ Job created successfully!"
echo ""
echo "📊 Monitor Progress:"
echo "-------------------"
echo "Watch jobs:  kubectl get jobs -n $NAMESPACE -w"
echo "View logs:   kubectl logs -n $NAMESPACE -l app=spark-job -f"
echo "Get pods:    kubectl get pods -n $NAMESPACE -l app=spark-job"
echo ""
echo "📦 Check Output:"
echo "---------------"
echo "List files:  aws s3 ls s3://spark-eks-auto-spark-data-l88pqy2k/output/"
echo "Download:    aws s3 cp s3://spark-eks-auto-spark-data-l88pqy2k/output/<filename> ."
echo ""
echo "🧹 Cleanup:"
echo "----------"
echo "Delete job:  kubectl delete job $JOB_NAME -n $NAMESPACE"
echo "Delete all:  kubectl delete jobs -n $NAMESPACE --all"
echo ""
