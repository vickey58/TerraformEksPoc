#!/usr/bin/env python3
"""
Spark Job Script for CSV Processing
This script:
1. Reads raw.csv from S3
2. Drops the 'country' column
3. Converts 'birthday' column to 'age' column
4. Saves processed data back to S3 with timestamp
"""

from pyspark.sql import SparkSession
from pyspark.sql.functions import col, year, current_date, to_date, lit
from datetime import datetime
import sys
import os

def calculate_age(birthday_col):
    """Calculate age from birthday"""
    return year(current_date()) - year(to_date(col(birthday_col), "yyyy-MM-dd"))

def main(s3_bucket):
    """Main function to process CSV data"""
    
    print("=" * 50)
    print("Initializing Spark Session...")
    print("=" * 50)
    
    spark = SparkSession.builder \
        .appName("CSV-Processor") \
        .config("spark.driver.memory", "512m") \
        .config("spark.executor.memory", "512m") \
        .config("spark.executor.cores", "1") \
        .config("spark.dynamicAllocation.enabled", "false") \
        .config("spark.executor.instances", "1") \
        .config("spark.hadoop.fs.s3a.impl", "org.apache.hadoop.fs.s3a.S3AFileSystem") \
        .config("spark.hadoop.fs.s3a.aws.credentials.provider", "com.amazonaws.auth.WebIdentityTokenCredentialsProvider") \
        .getOrCreate()
    
    spark.sparkContext.setLogLevel("WARN")
    
    try:
        input_path = f"s3a://{s3_bucket}/input/raw.csv"
        timestamp = datetime.now().strftime("%d_%m_%Y_%H_%M_%S")
        output_path = f"s3a://{s3_bucket}/output/processed_at_{timestamp}.csv"
        
        print(f"\n{'=' * 50}")
        print(f"Reading data from: {input_path}")
        print(f"{'=' * 50}\n")
        
        df = spark.read \
            .option("header", "true") \
            .option("inferSchema", "true") \
            .csv(input_path)
        
        print("Original Schema:")
        df.printSchema()
        print(f"\nOriginal row count: {df.count()}")
        
        print("\nOriginal data:")
        df.show(truncate=False)
        
        if "country" in df.columns:
            print("\n✓ Dropping 'country' column...")
            df_processed = df.drop("country")
        else:
            print("\n⚠ Warning: 'country' column not found")
            df_processed = df
        
        if "birthday" in df_processed.columns:
            print("✓ Converting 'birthday' to 'age'...")
            df_processed = df_processed.withColumn("age", calculate_age("birthday"))
            df_processed = df_processed.drop("birthday")
        elif "age" not in df_processed.columns:
            print("⚠ Warning: 'birthday' column not found")
            df_processed = df_processed.withColumn("age", lit(0))
        
        print("\nProcessed Schema:")
        df_processed.printSchema()
        
        print("\nProcessed data:")
        df_processed.show(truncate=False)
        
        print(f"\n{'=' * 50}")
        print(f"Writing data to: {output_path}")
        print(f"{'=' * 50}\n")
        
        df_processed.coalesce(1) \
            .write \
            .mode("overwrite") \
            .option("header", "true") \
            .csv(output_path)
        
        print(f"\n{'=' * 50}")
        print("✓ Job completed successfully!")
        print(f"{'=' * 50}")
        print(f"Output location: {output_path}")
        print(f"To view: aws s3 ls s3://{s3_bucket}/output/")
        print(f"{'=' * 50}\n")
        
        return True
        
    except Exception as e:
        print(f"\n{'=' * 50}")
        print("✗ Error processing data")
        print(f"{'=' * 50}")
        print(f"Error: {str(e)}")
        print(f"{'=' * 50}\n")
        
        import traceback
        traceback.print_exc()
        return False
        
    finally:
        print("\nStopping Spark session...")
        spark.stop()
        print("✓ Spark session stopped\n")

if __name__ == "__main__":
    print("\n" + "=" * 50)
    print("SPARK CSV PROCESSOR")
    print("=" * 50)
    
    if len(sys.argv) < 2:
        print("Error: S3 bucket name not provided")
        print("Usage: spark_job.py <s3_bucket_name>")
        sys.exit(1)
    
    s3_bucket = sys.argv[1]
    print(f"S3 Bucket: {s3_bucket}")
    print(f"AWS Region: {os.environ.get('AWS_REGION', 'not set')}")
    print("=" * 50 + "\n")
    
    success = main(s3_bucket)
    sys.exit(0 if success else 1)