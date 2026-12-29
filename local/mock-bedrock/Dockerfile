FROM python:3.12.8-alpine3.21
RUN pip install --no-cache-dir boto3==1.35.90 pypdf==5.1.0 \
 && adduser -D -u 10001 mock
USER mock
WORKDIR /app
COPY server.py .
ENV PYTHONUNBUFFERED=1
EXPOSE 9000
CMD ["python", "server.py"]
