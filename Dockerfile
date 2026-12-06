FROM python:3.12-slim


ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /app


COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

RUN useradd --system --no-create-home appuser
USER appuser

COPY app.py .

EXPOSE 8080

STOPSIGNAL SIGINT

CMD ["python3", "app.py"]

