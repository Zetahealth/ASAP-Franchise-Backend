
# syntax=docker/dockerfile:1
# check=error=true

# Ruby version should match .ruby-version
ARG RUBY_VERSION=3.4.5

# --------------------------------------------------
# BASE IMAGE
# --------------------------------------------------
FROM docker.io/library/ruby:${RUBY_VERSION}-slim AS base

WORKDIR /rails

# Runtime dependencies
# libmariadb3 provides the MySQL-compatible client library
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
    curl \
    libjemalloc2 \
    libvips \
    sqlite3 \
    libmariadb3 \
    && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

# Production environment
ENV RAILS_ENV="production" \
    RACK_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development:test"

# --------------------------------------------------
# BUILD STAGE
# --------------------------------------------------
FROM base AS build

# Build dependencies, including MySQL development headers
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y \
    build-essential \
    git \
    libyaml-dev \
    pkg-config \
    default-libmysqlclient-dev \
    && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

# Install gems
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ \
    "${BUNDLE_PATH}"/ruby/*/cache \
    "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    bundle exec bootsnap precompile --gemfile

# Copy application source
COPY . .

# Precompile Bootsnap
RUN bundle exec bootsnap precompile app/ lib/

# Precompile Rails assets without production secrets
RUN SECRET_KEY_BASE_DUMMY=1 \
    ./bin/rails assets:precompile

# --------------------------------------------------
# FINAL PRODUCTION IMAGE
# --------------------------------------------------
FROM base AS final

# Copy gems and application
COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build /rails /rails

# Create non-root Rails user
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 \
    --create-home --shell /bin/bash && \
    chown -R rails:rails db log storage tmp

USER 1000:1000

# Rails entrypoint
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Start Rails using Thruster
EXPOSE 80

CMD ["./bin/thrust", "./bin/rails", "server"]
