# Stage 1: install dependencies (build tools stay here)
FROM python:3.13-slim@sha256:608ead88b4be5e5f73e861b3fc7cc07076c9565a907051140a252e4d7be36534 AS build
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# Stage 2: small runtime image, no root
FROM python:3.13-slim@sha256:608ead88b4be5e5f73e861b3fc7cc07076c9565a907051140a252e4d7be36534
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app
# The app never installs packages at run time, so remove pip and the libraries bundled in it.
RUN python -m pip uninstall -y pip
COPY --from=build /install /usr/local
COPY app.py .
USER 10001:10001
EXPOSE 8080
CMD ["gunicorn", "--worker-tmp-dir", "/tmp", "-b", "0.0.0.0:8080", "app:app"]
