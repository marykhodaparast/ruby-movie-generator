
ARG RUBY_VERSION=4.0.2

# Runtime base
FROM docker.io/library/ruby:${RUBY_VERSION}-slim AS base

WORKDIR /rails

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
    curl ffmpeg libjemalloc2 libvips libpq5 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 \
    /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists/*

ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Build stage
FROM base AS build

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
    build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists/*

COPY vendor/ ./vendor/
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ \
    "${BUNDLE_PATH}"/ruby/*/cache \
    "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile -j 1 --gemfile

RUN echo "=== BUNDLE SIZE ===" && \
    du -sh /usr/local/bundle && \
    echo "=== RAILS PROJECT SIZE ===" && \
    du -sh /rails && \
    echo "=== LARGEST BUNDLE DIRECTORIES ===" && \
    du -h -d 2 /usr/local/bundle | sort -h | tail -20

COPY . .

RUN bundle exec bootsnap precompile -j 1 app/ lib/

RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile

# Final runtime stage
FROM base AS final

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /rails /rails

RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 \
    --create-home --shell /bin/bash && \
    chown -R rails:rails /rails /usr/local/bundle

USER 1000:1000

ENV PORT=3000
EXPOSE 3000
CMD ["sh", "-c", "exec ./bin/rails server -b 0.0.0.0 -p ${PORT:-3000}"]
