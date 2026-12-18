# syntax=docker/dockerfile:1
# check=error=true

# This Dockerfile is designed for production, not development. Build'n'run it by hand:
# docker build -t hanzi_trail .
# docker run -d -p 80:80 -e RAILS_MASTER_KEY=<value from config/master.key> --name hanzi_trail hanzi_trail

# For a containerized dev environment, see Dev Containers: https://guides.rubyonrails.org/getting_started_with_devcontainer.html

# The Ruby pin lives in .ruby-version, which mise and CI read directly.
# The FROM tag cannot be derived from a file, so the version is restated
# here; the guard below fails the build when the two drift.
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:$RUBY_VERSION-alpine AS base

# Re-declared so the stage body can reference the pre-FROM ARG.
ARG RUBY_VERSION

# Rails app lives here
WORKDIR /rails

# .ruby-version is the authority: refuse to build an image whose Ruby
# disagrees with the version mise and CI use.
COPY .ruby-version /tmp/.ruby-version
RUN test "$(cat /tmp/.ruby-version)" = "$RUBY_VERSION" || \
    { echo "Dockerfile ARG RUBY_VERSION=$RUBY_VERSION disagrees with .ruby-version ($(cat /tmp/.ruby-version))"; exit 1; } && \
    rm /tmp/.ruby-version

# Install base packages. bash is needed by bin/docker-entrypoint;
# postgresql18-client provides pg_dump 18.x matching the PostgreSQL 18 server.
RUN apk add --no-cache bash curl jemalloc postgresql18-client tzdata vips && \
    ln -s /usr/lib/libjemalloc.so.2 /usr/local/lib/libjemalloc.so

# Set production environment variables and enable jemalloc for reduced memory usage and latency.
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so" \
    MALLOC_CONF="dirty_decay_ms:1000,muzzy_decay_ms:0"

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apk add --no-cache build-base git libpq-dev pkgconf vips-dev yaml-dev

# Install application gems
COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    # -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
    bundle exec bootsnap precompile -j 1 --gemfile

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times.
# -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile




# Final stage for app image
FROM base

# Run and own only the runtime files as a non-root user for security
RUN addgroup -S -g 1000 rails && \
    adduser -S -D -u 1000 -G rails -h /home/rails -s /bin/sh rails
USER 1000:1000

# Copy built artifacts: gems, application
COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

# Entrypoint prepares the database.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Start server via Thruster by default, this can be overwritten at runtime
EXPOSE 8080
CMD ["./bin/thrust", "./bin/rails", "server"]
