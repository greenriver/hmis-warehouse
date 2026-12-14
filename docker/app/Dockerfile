# syntax = docker/dockerfile:1-experimental

###########################################
## Dependencies just needed during build ##
###########################################
ARG BUILD_TAG
ARG PG_MAJOR=17
FROM ruby:${BUILD_TAG} AS cert

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
  openssl \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /

RUN openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 \
  -subj "/C=US/ST=Vermont/L=Brattleboro/O=greenriver/CN=www.example.com" \
  -keyout key.pem -out cert.pem


#########################
## global dependencies ##
#########################

ARG BUILD_TAG
FROM ruby:${BUILD_TAG} AS base

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG USER_ID=10000
ARG GROUP_ID=10000

ARG BUNDLER_VERSION=2.7.2
ARG PG_MAJOR

LABEL "app"=open-path-warehouse
LABEL "ruby-version"=3.4.13

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=en_US.UTF-8
ENV LANGUAGE=en_US.UTF-8
ENV GEM_HOME=/bundle
ENV BUNDLE_JOBS=4
ENV BUNDLE_RETRY=3
ENV BUNDLE_PATH $GEM_HOME
ENV BUNDLE_APP_CONFIG=$BUNDLE_PATH
ENV BUNDLE_BIN=$BUNDLE_PATH/bin
ENV PATH /app/bin:$BUNDLE_BIN:/usr/lib/postgresql/${PG_MAJOR}/bin:$PATH
# https://github.com/sass/sassc-ruby/issues/146#issuecomment-542288556
# core dumps during precompile on github when using the pre-cache image pulled
# from ECR
ENV BUNDLE_BUILD__SASSC=--disable-march-tune-native
ENV RAILS_LOG_TO_STDOUT=true
ENV RAILS_SERVE_STATIC_FILES=true
# Tell Puppeteer to skip installing Chrome. We'll be using the installed package.
ENV PUPPETEER_SKIP_CHROMIUM_DOWNLOAD=true
ENV PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium
ENV GROVER_NO_SANDBOX=true
ENV CHROMIUM_PATH=/usr/bin/chromium

# Allow tls connection to database with verification
COPY docker/app/us-east-1-bundle.pem  /etc/ssl/certs/us-east-1-bundle.pem
# Deprecated and soon to expire
COPY docker/app/rds-combined-ca-bundle.pem /etc/ssl/certs/rds-combined-ca-bundle.pem

RUN groupadd -g ${GROUP_ID} app-user \
  && useradd -l -u ${USER_ID} -g app-user -s /bin/bash -d /home/app-user -m app-user \
  && mkdir /app /bundle \
  && chown app-user:app-user /bundle /app

# Add PostgreSQL official repository, NodeJS and Yarn repositories
RUN apt-get update \
  && apt-get install -y --no-install-recommends curl ca-certificates lsb-release gnupg \
  && sh -c 'echo "deb https://apt.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" > /etc/apt/sources.list.d/pgdg.list' \
  && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor -o /etc/apt/trusted.gpg.d/postgresql.gpg \
  && curl -fsSL https://deb.nodesource.com/setup_24.x | bash -s -- -y \
  && apt-get update \
  && apt-get remove -y nodejs \
  && rm -rf /var/lib/apt/lists/*

# Runtime packages only; compilers and headers live in build-deps.
# The lib* runtime packages are what the native gems link or FFI-load.
RUN apt-get update && apt-get upgrade -y \
  && apt-get install -y --no-install-recommends \
  awscli \
  bash \
  chromium \
  chromium-common \
  dbus \
  dbus-user-session \
  expect \
  file \
  fonts-dejavu \
  fonts-droid-fallback \
  fonts-freefont-ttf \
  fonts-liberation \
  git \
  gnupg-agent \
  gpg \
  imagemagick \
  less \
  lftp \
  libcurl4t64 \
  libffi8 \
  libfreetype6 \
  libgeos-c1t64 \
  libglib2.0-0t64 \
  libheif1 \
  libicu76 \
  liblz4-1 \
  libmagic1t64 \
  libproj25 \
  libsodium23 \
  libsybdb5 \
  libx11-6 \
  libxext6 \
  libxrender1 \
  libyaml-0-2 \
  libzstd1 \
  openssh-client \
  sshpass \
  proj-bin \
  locales-all \
  nodejs \
  p7zip-full \
  poppler-utils \
  postgis \
  postgresql-client \
  postgresql-client-${PG_MAJOR} \
  ripgrep \
  pinentry-tty \
  shared-mime-info \
  ssh \
  tar \
  tini \
  tmux \
  tzdata \
  unzip \
  vim \
  zip \
  && rm -rf /var/lib/apt/lists/* \
  && npm install -g yarn@1.22.22

WORKDIR /app

# Shim legacy gemspecs that still call the removed Gem::Specification#has_rdoc=
COPY docker/app/has_rdoc_patch.rb /usr/local/lib/ruby/has_rdoc_patch.rb
ENV RUBYOPT="-r/usr/local/lib/ruby/has_rdoc_patch.rb ${RUBYOPT}"

# rexml: CVE-2025-58767, rack: CVE in system gem shipped with base image — both must be explicitly updated since they're bundled with ruby
# gem cleanup removes old gemspecs that vulnerability scanners (e.g. Trivy) would otherwise flag
# net-imap is a bundled gem baked into the Ruby install; the app loads the Gemfile.lock version
# instead, so the bundled copy (whatever version this Ruby ships) is removed to keep Trivy from
# flagging it.
RUN gem update --system \
  && gem update rexml rack \
  && gem cleanup rexml rack \
  && gem uninstall -i /usr/local/lib/ruby/gems/3.4.0 net-imap --all --executables \
  && gem install bundler --version=${BUNDLER_VERSION} \
  && bundle config set --local path /bundle \
  && chown -R app-user:app-user /bundle \
  && echo 'America/New_York' > /etc/timezone \
  && chmod a+w /etc/timezone

USER ${USER_ID}

CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]

###################################################
## Compilers and headers for gems and pg_repack ##
###################################################

FROM base AS build-deps

USER root

RUN apt-get update \
  && apt-get install -y --no-install-recommends \
  build-essential \
  freetds-dev \
  libcurl4-openssl-dev \
  libffi-dev \
  libfreetype-dev \
  libgeos-dev \
  libharfbuzz-dev \
  libicu-dev \
  libmagic-dev \
  libpq-dev \
  libproj-dev \
  libreadline-dev \
  libsodium-dev \
  libxml2-dev \
  libxslt1-dev \
  libyaml-dev \
  libzstd-dev \
  liblz4-dev \
  postgresql-server-dev-all \
  && rm -rf /var/lib/apt/lists/*

# Install custom pg_repack versions
COPY docker/app/install_pg_repack.sh /usr/local/bin/install_pg_repack.sh
RUN chmod +x /usr/local/bin/install_pg_repack.sh \
  && /usr/local/bin/install_pg_repack.sh \
  && PG_BIN_DIR=$(pg_config --bindir) \
  && echo "export PATH=$PG_BIN_DIR:\$PATH" >> /etc/bash.bashrc

USER ${USER_ID}

#########################################
## Stage/target for use in development ##
#########################################

FROM build-deps AS dev-build

USER root

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

RUN install -m 0755 -d /etc/apt/keyrings \
  && curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
  && chmod a+r /etc/apt/keyrings/docker.gpg \
  && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list

COPY docker/app/entrypoint.dev.sh /usr/bin/
COPY docker/app/entrypoint.spec.sh /usr/bin/
COPY docker/app/entrypoint.dj-eks-test.sh /usr/bin/
ENTRYPOINT ["/usr/bin/entrypoint.dev.sh"]

RUN git config --global --add safe.directory /app \
  && apt-get update \
  && apt-get install -y --no-install-recommends \
  docker-ce-cli \
  less \
  python3 \
  zsh \
  jq yq \
  openssh-client \
  && rm -rf /var/lib/apt/lists/*

USER ${USER_ID}

#########################################
## Gems and assets, built for prod-build ##
#########################################

FROM build-deps AS builder

COPY --chown=app-user:app-user --from=cert /key.pem /cert.pem /app/config/
COPY --chown=app-user:app-user Gemfile Gemfile.lock ./

# Gems ship their own development lockfiles (e.g. cable_ready's Gemfile.lock and yarn.lock).
# The app never loads them, but image scanners report every pinned version in them.
RUN bundle config without development test doc \
  && bundle install \
  && find /bundle -name "*.o" -exec rm {} \; \
  && find /bundle -name "*.c" -exec rm {} \; \
  && find /bundle -path '*/gems/*' -type f \( -name Gemfile.lock -o -name gems.locked -o -name yarn.lock -o -name package-lock.json \) -delete \
  && mkdir -p public/assets var

COPY --chown=app-user:app-user . ./

# Sprockets only adds asset directories that exist when Rails boots, and assets:precompile boots
# before javascript:build writes app/assets/builds. Without this, `link_tree ../builds` skips every
# esbuild bundle without error and production compiles them on first request.
RUN mkdir -p app/assets/builds
COPY --chown=app-user:app-user sample.irbrc ./.irbrc
COPY --chown=app-user:app-user docker/app/REVISION ./
COPY --chown=app-user:app-user docker/app/GIT_BRANCH ./
COPY --chown=app-user:app-user docker/app/database.open-path-warehouse.yml ./config/database.yml

# NOTE: The following ENV are required for assets compilation to run, but not actually used
# to change the assets in any way
RUN SECRET_KEY_BASE=dummysecretdummysecretdummysecretdummysecretdummysecret RAILS_ENV=production CLIENT=warehouse DATABASE_ADAPTER=postgresql DATABASE_HOST=postgres DATABASE_PASS=postgres DATABASE_USER=postgres DEFAULT_FROM=greenriver.testing@mailinator.com ENCRYPTION_KEY=strongEncryptionstrongEncryptionstrongEncryption HEALTH_DATABASE_ADAPTER=postgresql HEALTH_DATABASE_HOST=postgres HEALTH_DATABASE_PASS=postgres HEALTH_DATABASE_USER=postgres REPORTING_DATABASE_ADAPTER=postgresql REPORTING_DATABASE_HOST=postgres REPORTING_DATABASE_PASS=postgres REPORTING_DATABASE_USER=postgres WAREHOUSE_DATABASE_ADAPTER=postgis WAREHOUSE_DATABASE_HOST=postgres WAREHOUSE_DATABASE_PASS=postgres WAREHOUSE_DATABASE_USER=postgres WAREHOUSE_DATABASE_DB=warehouse_db HEALTH_DATABASE_DB=health_db REPORTING_DATABASE_DB=reporting_db DISABLE_SPRING=1 bundle exec rails assets:precompile

# assets:precompile runs yarn install; some npm packages ship their own lockfiles too (e.g. uri-js's
# yarn.lock). The app's own /app/yarn.lock is outside node_modules and stays.
RUN rm -rf tmp/* \
  && mkdir -p tmp/pids \
  && { [ ! -d /app/node_modules ] || find /app/node_modules -mindepth 2 -type f \( -name yarn.lock -o -name package-lock.json -o -name Gemfile.lock -o -name gems.locked \) -delete; }

########################################
## Stage/target for use in production ##
########################################

FROM base AS prod-build

COPY docker/app/entrypoint.sh /usr/bin/
ENTRYPOINT ["tini", "--", "/usr/bin/entrypoint.sh"]

# Only build outputs come across; compilers and the yarn cache stay in builder.
COPY --from=builder /usr/lib/postgresql/${PG_MAJOR}/bin/pg_repack* /usr/lib/postgresql/${PG_MAJOR}/bin/
COPY --chown=app-user:app-user --from=builder /bundle /bundle
COPY --chown=app-user:app-user --from=builder /app /app

# Bake bootsnap's cache (tmp/cache) into the image so pods don't boot cold
RUN bundle exec bootsnap precompile --gemfile app/ lib/ config/ drivers/

# Remove npm and yarn — they're only needed during asset compilation.
# Node itself is kept for puppeteer (PDF generation via grover).
# Trivy flags CVEs in npm's bundled node_modules (/usr/lib/node_modules/npm/node_modules),
# which are unreachable at runtime, so we drop the whole package managers here.
USER root
RUN rm -rf /usr/lib/node_modules/npm /usr/lib/node_modules/yarn \
  && rm -f /usr/bin/npm /usr/bin/npx /usr/bin/yarn /usr/bin/yarnpkg

USER ${USER_ID}
