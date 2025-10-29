#!/usr/bin/env python3
"""
Flask Web Server for Triggering Spark Jobs
This server provides HTTP endpoints to trigger Spark job execution
Users access the ALB DNS to start processing
"""

from flask import Flask, jsonify, render_template_string
import subprocess
import os
import boto3
from datetime import datetime
import logging

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = Flask(__name__)

# Get environment variables
S3_BUCKET = os.environ.get('S3_BUCKET', '')
AWS_REGION = os.environ.get('AWS_REGION', 'us-east-1')

# HTML template for the web interface
HTML_TEMPLATE = """
<!DOCTYPE html>
<html>
<head>
    <title>Spark Job Executor</title>
    <style>
        body {
            font-family: Arial, sans-serif;
            max-width: 800px;
            margin: 50px auto;
            padding: 20px;
            background-color: #f5f5f5;
        }
        .container {
            background-color: white;
            padding: 30px;
            border-radius: 10px;
            box-shadow: 0 2px 10px rgba(0,0,0,0.1);
        }
        h1 {
            color: #333;
            text-align: center;
        }
        .button {
            background-color: #4CAF50;
            color: white;
            padding: 15px 32px;
            text-align: center;
            text-decoration: none;
            display: inline-block;
            font-size: 16px;
            margin: 20px auto;
            cursor: pointer;
            border: none;
            border-radius: 5px;
            width: 100%;
        }
        .button:hover {
            background-color: #45a049;
        }
        .status {
            margin-top: 20px;
            padding: 15px;
            border-radius: 5px;
            display: none;
        }
        .success {
            background-color: #d4edda;
            color: #155724;
            border: 1px solid #c3e6cb;
        }
        .error {
            background-color: #f8d7da;
            color: #721c24;
            border: 1px solid #f5c6cb;
        }
        .info {
            background-color: #d1ecf1;
            color: #0c5460;
            border: 1px solid #bee5eb;
        }
        .loading {
            text-align: center;
            display: none;
        }
        .spinner {
            border: 4px solid #f3f3f3;
            border-top: 4px solid #3498db;
            border-radius: 50%;
            width: 40px;
            height: 40px;
            animation: spin 1s linear infinite;
            margin: 20px auto;
        }
        @keyframes spin {
            0% { transform: rotate(0deg); }
            100% { transform: rotate(360deg); }
        }
        pre {
            background-color: #f4f4f4;
            padding: 10px;
            border-radius: 5px;
            overflow-x: auto;
        }
    </style>
</head>
<body>
    <div class="container">
        <h1>🚀 Spark Job Executor</h1>
        <p style="text-align: center; color: #666;">
            Click the button below to process the CSV file stored in S3
        </p>
        
        <button class="button" onclick="executeJob()">Execute Spark Job</button>
        
        <div class="loading" id="loading">
            <div class="spinner"></div>
            <p>Processing... Please wait...</p>
        </div>
        
        <div class="status" id="status"></div>
    </div>

    <script>
        function executeJob() {
            document.getElementById('loading').style.display = 'block';
            document.getElementById('status').style.display = 'none';
            document.querySelector('.button').disabled = true;
            
            fetch('/execute', {
                method: 'POST'
            })
            .then(response => response.json())
            .then(data => {
                document.getElementById('loading').style.display = 'none';
                document.querySelector('.button').disabled = false;
                
                const statusDiv = document.getElementById('status');
                statusDiv.style.display = 'block';
                
                if (data.status === 'success') {
                    statusDiv.className = 'status success';
                    statusDiv.innerHTML = '<h3>✓ Job Completed Successfully!</h3>' +
                                        '<p><strong>Output File:</strong> ' + data.output_file + '</p>' +
                                        '<p><strong>S3 Bucket:</strong> ' + data.s3_bucket + '</p>' +
                                        '<pre>' + data.message + '</pre>';
                } else {
                    statusDiv.className = 'status error';
                    statusDiv.innerHTML = '<h3>✗ Job Failed</h3>' +
                                        '<p>' + data.message + '</p>' +
                                        '<pre>' + data.error + '</pre>';
                }
            })
            .catch(error => {
                document.getElementById('loading').style.display = 'none';
                document.querySelector('.button').disabled = false;
                
                const statusDiv = document.getElementById('status');
                statusDiv.style.display = 'block';
                statusDiv.className = 'status error';
                statusDiv.innerHTML = '<h3>✗ Request Failed</h3>' +
                                    '<p>Error: ' + error.message + '</p>';
            });
        }
    </script>
</body>
</html>
"""

@app.route('/')
def index():
    """Main page with button to trigger Spark job"""
    return render_template_string(HTML_TEMPLATE)

@app.route('/health')
def health():
    """Health check endpoint for ALB"""
    return jsonify({"status": "healthy", "timestamp": datetime.now().isoformat()}), 200

@app.route('/execute', methods=['POST'])
def execute_job():
    """Execute the Spark job"""
    try:
        logger.info(f"Starting Spark job execution for bucket: {S3_BUCKET}")
        
        # Run Spark job using spark-submit
        cmd = [
            '/opt/spark/bin/spark-submit',
            '--master', 'local[1]',
            '--driver-memory', os.environ.get('SPARK_DRIVER_MEMORY', '512m'),
            '--executor-memory', os.environ.get('SPARK_EXECUTOR_MEMORY', '512m'),
            '--conf', 'spark.driver.maxResultSize=256m',
            '--conf', 'spark.sql.shuffle.partitions=2',
            '--packages', 'org.apache.hadoop:hadoop-aws:3.3.4,com.amazonaws:aws-java-sdk-bundle:1.12.367',
            '/app/spark_job.py',
            S3_BUCKET
        ]
        
        logger.info(f"Executing command: {' '.join(cmd)}")
        
        # Execute the command
        result = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=300  # 5 minutes timeout
        )
        
        if result.returncode == 0:
            timestamp = datetime.now().strftime("%d_%m_%Y_%H_%M_%S")
            output_file = f"output/processed_at_{timestamp}.csv"
            
            logger.info(f"Job completed successfully. Output: {output_file}")
            
            return jsonify({
                "status": "success",
                "message": "Spark job completed successfully",
                "output_file": output_file,
                "s3_bucket": S3_BUCKET,
                "stdout": result.stdout[-500:] if len(result.stdout) > 500 else result.stdout
            }), 200
        else:
            logger.error(f"Job failed with return code {result.returncode}")
            logger.error(f"Error output: {result.stderr}")
            
            return jsonify({
                "status": "error",
                "message": "Spark job failed",
                "error": result.stderr[-500:] if len(result.stderr) > 500 else result.stderr,
                "return_code": result.returncode
            }), 500
            
    except subprocess.TimeoutExpired:
        logger.error("Job execution timed out")
        return jsonify({
            "status": "error",
            "message": "Job execution timed out after 5 minutes"
        }), 500
    except Exception as e:
        logger.error(f"Unexpected error: {str(e)}")
        return jsonify({
            "status": "error",
            "message": f"Unexpected error: {str(e)}"
        }), 500

@app.route('/list-files')
def list_files():
    """List all processed files in S3"""
    try:
        s3 = boto3.client('s3', region_name=AWS_REGION)
        response = s3.list_objects_v2(Bucket=S3_BUCKET, Prefix='output/')
        
        files = []
        if 'Contents' in response:
            for obj in response['Contents']:
                files.append({
                    'key': obj['Key'],
                    'size': obj['Size'],
                    'last_modified': obj['LastModified'].isoformat()
                })
        
        return jsonify({
            "status": "success",
            "bucket": S3_BUCKET,
            "files": files
        }), 200
    except Exception as e:
        return jsonify({
            "status": "error",
            "message": str(e)
        }), 500

if __name__ == '__main__':
    logger.info(f"Starting Flask server on port 8080")
    logger.info(f"S3 Bucket: {S3_BUCKET}")
    logger.info(f"AWS Region: {AWS_REGION}")
    app.run(host='0.0.0.0', port=8080, debug=False)