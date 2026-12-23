<?php
// Redis check for the Railway entrypoint: exit 0 connected, 2 password refused, 3 unreachable.
error_reporting(0);
try {
    $redis = new Redis();
    $redis->connect(getenv('REDIS_HOST') ?: '', (int) (getenv('REDIS_PORT') ?: 6379), 5);
} catch (Throwable $e) {
    echo $e->getMessage(), "\n";
    exit(3);
}
try {
    $redis->auth(getenv('REDIS_PASSWORD'));
    $redis->ping();
} catch (Throwable $e) {
    echo $e->getMessage(), "\n";
    // While it loads its data Redis answers LOADING: that is a matter of waiting.
    exit(str_contains($e->getMessage(), 'LOADING') ? 3 : 2);
}
