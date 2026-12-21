<?php

return [
    'paths' => ['api/*'],
    'allowed_methods' => ['*'],
    'allowed_origins' => [
        'https://pre-flight-frontend-mocha.vercel.app',
    ],
    'allowed_origins_patterns' => [
        '#^https://pre-flight-frontend-.*\.vercel\.app$#',
    ],
    'allowed_headers' => ['*'],
    'exposed_headers' => [],
    'max_age' => 0,
    'supports_credentials' => false,
];