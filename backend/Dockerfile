# StockFlow API: Perl 5 + Mojolicious, a preforking szerverrel kiszolgálva.
# Többlépcsős build: a fordításhoz szükséges csomagok (build-essential,
# libpq-dev) csak a build fázisban vannak, a futtató image-be csak a libpq5 kerül.
FROM perl:5.38-slim AS base

RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq5 \
 && rm -rf /var/lib/apt/lists/*

FROM base AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential libpq-dev \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY cpanfile ./
RUN cpanm --notest --quiet --installdeps . && rm -rf /root/.cpanm

FROM base
COPY --from=build /usr/local/lib/perl5 /usr/local/lib/perl5
COPY --from=build /usr/local/bin /usr/local/bin
WORKDIR /app
COPY bin ./bin
COPY lib ./lib
COPY migrations ./migrations
COPY docker-entrypoint.sh /usr/local/bin/stockflow-entrypoint

# Az API nem root felhasználóként fut.
RUN useradd --system --home /app stockflow
USER stockflow

ENV MOJO_MODE=production \
    STOCKFLOW_MIGRATIONS_DIR=/app/migrations
EXPOSE 3001
# A health check a slim image-ben is elérhető HTTP::Tiny modult használja (nincs curl).
HEALTHCHECK --interval=10s --timeout=3s --retries=5 \
  CMD perl -MHTTP::Tiny -e 'exit(HTTP::Tiny->new->get("http://127.0.0.1:3001/api/v1/health")->{success} ? 0 : 1)'

ENTRYPOINT ["stockflow-entrypoint"]
CMD ["bin/stockflow", "prefork", "-l", "http://*:3001", "-w", "4"]
