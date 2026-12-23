<?php
// Creates the first account the way OpnForm's sign-up page does (RegisterController), from
// the command line and before nginx opens: whoever signs up first on a fresh OpnForm owns it,
// and once there is an account sign-up needs an invitation. Later, a changed ADMIN_PASSWORD
// becomes the owner's new password (the way back in without email); nothing else is touched.
use App\Models\User;
use App\Models\UserWorkspace;
use App\Models\Workspace;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

if (PHP_SAPI !== 'cli') {
    exit(1);
}
chdir('/usr/share/nginx/html');
require '/usr/share/nginx/html/vendor/autoload.php';
$app = require '/usr/share/nginx/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

$password = (string) getenv('ADMIN_PASSWORD');
// A hash of the last ADMIN_PASSWORD applied, on the volume.
$record = '/usr/share/nginx/html/storage/.railway/admin-password';
$applied = is_file($record) ? trim((string) file_get_contents($record)) : '';
$remember = function () use ($record, $password): void {
    file_put_contents($record, password_hash(hash('sha256', $password), PASSWORD_BCRYPT) . "\n");
    chmod($record, 0600);
};

if (!User::max('id')) {
    $email = strtolower(trim((string) getenv('ADMIN_EMAIL')));
    DB::transaction(function () use ($email, $password): void {
        $workspace = Workspace::create(['name' => 'My Workspace', 'icon' => '🧪']);
        $user = User::create([
            'name' => getenv('ADMIN_NAME') ?: 'Admin',
            'email' => $email,
            'password' => bcrypt($password),
            'hear_about_us' => 'other',
            'meta' => ['registration_ip' => null],
        ]);
        UserWorkspace::create(['workspace_id' => $workspace->id, 'user_id' => $user->id, 'role' => 'admin']);
    });
    $remember();
    echo "account $email created\n";
    exit(0);
}
if ($password === '') {
    exit(0);
}
if ($applied === '') {
    // A volume without the record (a restored site): note the value, change nothing.
    $remember();
} elseif (!password_verify(hash('sha256', $password), $applied)) {
    exec('php /usr/local/share/railway/check.php password ADMIN_PASSWORD', $out, $unusable);
    if ($unusable) {
        echo "ADMIN_PASSWORD was changed but breaks OpnForm's password rules: ignored\n";
        exit(0);
    }
    $owner = User::orderBy('id')->first();
    $owner->password = bcrypt($password);
    $owner->setRememberToken(Str::random(60));
    $owner->save(); // OpnForm signs the account out everywhere when its password changes
    $remember();
    echo "ADMIN_PASSWORD was changed: it is now the password of {$owner->email}\n";
}
