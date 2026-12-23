<?php
// Checks of variables for the Railway entrypoint: exit 0 when the value is usable.
$value = (string) getenv($argv[2] ?? '');
exit(match ($argv[1] ?? '') {
    // A Laravel key: base64: and 32 bytes.
    'key' => str_starts_with($value, 'base64:') && strlen((string) base64_decode(substr($value, 7), true)) === 32,
    'email' => (bool) filter_var($value, FILTER_VALIDATE_EMAIL),
    // OpnForm's own rules for a password (RegisterController).
    'password' => mb_strlen($value) >= 8 && strlen($value) <= 72
        && preg_match('/[A-Za-z]/', $value) && preg_match('/[0-9]/', $value)
        && preg_match('/[@$!%*#?&\-_+=.,:;<>^()[\]{}|~]/', $value),
    default => false,
} ? 0 : 1);
