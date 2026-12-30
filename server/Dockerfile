FROM ruby:3.3-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libpq-dev libyaml-dev pkg-config && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV RAILS_ENV=production BUNDLE_WITHOUT=development:test BUNDLE_PATH=/gems
COPY Gemfile Gemfile.lock ./
RUN bundle install && rm -rf /gems/ruby/*/cache

FROM ruby:3.3-slim
RUN apt-get update && apt-get install -y --no-install-recommends libpq5 curl && rm -rf /var/lib/apt/lists/* && useradd --create-home app
WORKDIR /app
ENV RAILS_ENV=production BUNDLE_WITHOUT=development:test BUNDLE_PATH=/gems
COPY --from=build /gems /gems
COPY --chown=app:app . .
RUN mkdir -p tmp log && chown app:app tmp log
USER app
EXPOSE 3000
CMD ["sh", "-c", "bin/rails db:prepare && exec bundle exec puma -C config/puma.rb"]
