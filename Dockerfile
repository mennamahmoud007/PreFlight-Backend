FROM dunglas/frankenphp:1-php8.4-bookworm

RUN install-php-extensions pdo_mysql intl zip

FROM dunglas/frankenphp:1-php8.4-bookworm

RUN install-php-extensions pdo_mysql intl zip

RUN setcap -r /usr/local/bin/frankenphp

ENV COMPOSER_ALLOW_SUPERUSER=1

WORKDIR /app
COPY . .

RUN composer install --no-dev --no-interaction --optimize-autoloader \
    && mkdir -p storage/framework/cache storage/framework/sessions storage/framework/views bootstrap/cache \
    && chmod -R 777 storage bootstrap/cache

COPY Caddyfile /etc/frankenphp/Caddyfile

ENV APP_ENV=production \
    APP_DEBUG=false \
    LOG_CHANNEL=stderr \
    CACHE_STORE=array \
    SESSION_DRIVER=array \
    QUEUE_CONNECTION=sync

CMD ["frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile"]