<?php
// Postgres check for the Railway entrypoint: exit 0 connected, 2 credentials or database
// refused, 3 unreachable. When connected it prints "installed" once there is an account,
// else "empty".
try {
    $db = new PDO(
        sprintf('pgsql:host=%s;port=%s;dbname=%s;connect_timeout=5', getenv('DB_HOST'), getenv('DB_PORT') ?: '5432', getenv('DB_DATABASE')),
        (string) getenv('DB_USERNAME'),
        (string) getenv('DB_PASSWORD'),
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]
    );
} catch (PDOException $e) {
    $message = trim(preg_replace('/^SQLSTATE\[\w+\] \[\d+\] /', '', $e->getMessage()));
    echo $message, "\n";
    exit(preg_match('/authentication failed|(role|database) ".*" does not exist|permission denied/', $message) ? 2 : 3);
}
$users = $db->query("SELECT to_regclass('public.users')")->fetchColumn();
echo $users && $db->query('SELECT 1 FROM users LIMIT 1')->fetchColumn() ? 'installed' : 'empty', "\n";
