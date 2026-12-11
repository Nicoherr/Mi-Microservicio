# Multi-stage Dockerfile para optimización de imagen y seguridad

# Stage 1: Build application usando imagen base con Gradle instalado
FROM gradle:8.14-jdk17-alpine AS builder
WORKDIR /app
USER root
RUN chown gradle:gradle /app
USER gradle
ENTRYPOINT []

# Copy gradle configuration files first for caching
COPY --chown=gradle:gradle build.gradle.kts settings.gradle.kts ./
RUN gradle dependencies --max-workers=2 --no-daemon || true

# Copy source code and build bootJar
COPY --chown=gradle:gradle src src
RUN gradle bootJar --max-workers=2 --no-daemon -x test

# Stage 2: Runtime image lightweight & secure
FROM eclipse-temurin:25-jre-alpine AS runner
WORKDIR /app

# Aplicar parches de seguridad de Alpine publicados después de la imagen base (ej. sqlite-libs)
RUN apk upgrade --no-cache

# Create non-root user and group
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

# Copy compiled jar from builder stage
COPY --from=builder /app/build/libs/product-service-0.0.1-SNAPSHOT.jar app.jar
RUN chown -R appuser:appgroup /app

USER appuser

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget --quiet --tries=1 --spider http://localhost:8080/actuator/health || exit 1

ENTRYPOINT ["java", "-jar", "app.jar"]
