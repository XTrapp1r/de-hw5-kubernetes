FROM python:3.14-slim
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --no-compile -r requirements.txt
COPY src/ src/
RUN mkdir work results && chown 1000:1000 work results
USER 1000:1000
CMD ["python", "src/k8s_run.py"]
