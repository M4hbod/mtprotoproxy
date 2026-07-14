FROM python:3-slim

RUN pip install --no-cache-dir cryptography uvloop

WORKDIR /home/tgproxy

COPY mtprotoproxy.py .

ENTRYPOINT ["python3", "mtprotoproxy.py"]
