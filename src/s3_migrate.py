import hashlib
import os
import sys

import boto3
from botocore.config import Config


def client(url):
    return boto3.client("s3", endpoint_url=url, config=Config(s3={"addressing_style": "path"}))


def main():
    env = os.environ.get
    bucket = env("BUCKET", "hh-lake")
    prefixes = env("PREFIXES", "raw/ ref/").split()
    src, dst = client(env("SRC_ENDPOINT")), client(env("DST_ENDPOINT"))
    print(f"источник {env('SRC_ENDPOINT')} -> приёмник {env('DST_ENDPOINT')}, бакет {bucket}, префиксы {prefixes}")
    if bucket not in [b["Name"] for b in dst.list_buckets()["Buckets"]]:
        dst.create_bucket(Bucket=bucket)
        print(f"создан бакет {bucket}")
    total = 0
    for prefix in prefixes:
        for page in src.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=prefix):
            for obj in page.get("Contents", []):
                key = obj["Key"]
                o = src.get_object(Bucket=bucket, Key=key)
                body = o["Body"].read()
                md5 = hashlib.md5(body).hexdigest()
                dst.put_object(Bucket=bucket, Key=key, Body=body, ContentType=o.get("ContentType", "binary/octet-stream"))
                back = hashlib.md5(dst.get_object(Bucket=bucket, Key=key)["Body"].read()).hexdigest()
                ok = "OK" if back == md5 and len(body) == obj["Size"] else "MISMATCH"
                print(f"{key}: {len(body)} байт md5 {md5} -> {back} {ok}")
                if ok != "OK":
                    sys.exit(1)
                total += len(body)
    print(f"перенесено {total} байт")


if __name__ == "__main__":
    main()
