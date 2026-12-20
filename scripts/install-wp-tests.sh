#!/usr/bin/env bash
# Adapted from WordPress plugin test scaffold installer.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <db-name> <db-user> <db-pass> [db-host] [wp-version] [skip-db-create]" >&2
  exit 1
fi

DB_NAME="$1"
DB_USER="$2"
DB_PASS="$3"
DB_HOST="${4:-localhost}"
WP_VERSION="${5:-latest}"
SKIP_DB_CREATE="${6:-false}"

WP_CORE_DIR="${WP_CORE_DIR:-/tmp/wordpress}"
WP_TESTS_DIR="${WP_TESTS_DIR:-/tmp/wordpress-tests-lib}"

download() {
  if command -v curl >/dev/null 2>&1; then
    curl --fail --location --show-error --silent --retry 3 "$1" --output "$2"
  elif command -v wget >/dev/null 2>&1; then
    wget --tries=3 -nv -O "$2" "$1"
  else
    echo "Error: neither curl nor wget is available." >&2
    exit 1
  fi
}

archive="$(mktemp "${TMPDIR:-/tmp}/wordpress-tests.XXXXXX")"
trap 'rm -f "$archive"' EXIT

if [[ ! -f "$WP_CORE_DIR/wp-includes/version.php" ]]; then
  echo "Downloading WordPress core ($WP_VERSION)..."
  mkdir -p "$WP_CORE_DIR"
  if [[ "$WP_VERSION" == "latest" ]]; then
    download "https://wordpress.org/latest.tar.gz" "$archive"
  else
    download "https://wordpress.org/wordpress-${WP_VERSION}.tar.gz" "$archive"
  fi
  tar -xzf "$archive" --strip-components=1 -C "$WP_CORE_DIR"
fi

installed_version="$(php -r 'require $argv[1]; echo $wp_version;' "$WP_CORE_DIR/wp-includes/version.php")"
if [[ ! "$installed_version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  echo "Error: unsupported installed WordPress version: $installed_version" >&2
  exit 1
fi
if [[ "$WP_VERSION" != "latest" && "$WP_VERSION" != "$installed_version" && "${WP_VERSION%.0}" != "${installed_version%.0}" ]]; then
  echo "Error: $WP_CORE_DIR contains WordPress $installed_version, not $WP_VERSION." >&2
  exit 1
fi

tests_tag="$installed_version"
if [[ "$tests_tag" =~ ^[0-9]+\.[0-9]+$ ]]; then
  tests_tag="${tests_tag}.0"
fi

if [[ ! -f "$WP_TESTS_DIR/includes/functions.php" || ! -f "$WP_TESTS_DIR/includes/bootstrap.php" || ! -f "$WP_TESTS_DIR/includes/class-basic-object.php" || ! -f "$WP_TESTS_DIR/includes/testcase.php" || ! -d "$WP_TESTS_DIR/data" || ! -f "$WP_TESTS_DIR/.pdfjs-wordpress-version" || "$(cat "$WP_TESTS_DIR/.pdfjs-wordpress-version")" != "$installed_version" ]]; then
  echo "Downloading WordPress $installed_version test library..."
  mkdir -p "$WP_TESTS_DIR"
  download "https://codeload.github.com/WordPress/wordpress-develop/tar.gz/refs/tags/$tests_tag" "$archive"
  tar -xzf "$archive" --strip-components=3 -C "$WP_TESTS_DIR" \
    "wordpress-develop-$tests_tag/tests/phpunit/includes" \
    "wordpress-develop-$tests_tag/tests/phpunit/data"
  printf '%s\n' "$installed_version" > "$WP_TESTS_DIR/.pdfjs-wordpress-version"
fi

for required in includes/functions.php includes/bootstrap.php includes/class-basic-object.php includes/testcase.php; do
  if [[ ! -f "$WP_TESTS_DIR/$required" ]]; then
    echo "Error: WordPress test library is missing $required." >&2
    exit 1
  fi
done

if [[ ! -f "$WP_TESTS_DIR/wp-tests-config.php" ]]; then
  echo "Generating wp-tests-config.php..."
  WP_TEST_CONFIG_DIR="$WP_TESTS_DIR" WP_TEST_CORE_DIR="$WP_CORE_DIR" \
    WP_TEST_DB_NAME="$DB_NAME" WP_TEST_DB_USER="$DB_USER" \
    WP_TEST_DB_PASS="$DB_PASS" WP_TEST_DB_HOST="$DB_HOST" php <<'PHP'
<?php
$constants = array(
	'ABSPATH'        => rtrim( getenv( 'WP_TEST_CORE_DIR' ), '/' ) . '/',
	'DB_NAME'        => getenv( 'WP_TEST_DB_NAME' ),
	'DB_USER'        => getenv( 'WP_TEST_DB_USER' ),
	'DB_PASSWORD'    => getenv( 'WP_TEST_DB_PASS' ),
	'DB_HOST'        => getenv( 'WP_TEST_DB_HOST' ),
	'DB_CHARSET'     => 'utf8mb4',
	'DB_COLLATE'     => '',
	'WP_TESTS_DOMAIN' => 'example.org',
	'WP_TESTS_EMAIL'  => 'admin@example.org',
	'WP_TESTS_TITLE'  => 'Test Blog',
	'WP_PHP_BINARY'   => 'php',
	'WPLANG'          => '',
);
$config = "<?php\n";
foreach ( $constants as $name => $value ) {
	$config .= 'define( ' . var_export( $name, true ) . ', ' . var_export( $value, true ) . " );\n";
}
$config .= "\$table_prefix = 'wptests_';\n";
if ( false === file_put_contents( getenv( 'WP_TEST_CONFIG_DIR' ) . '/wp-tests-config.php', $config ) ) {
	fwrite( STDERR, "Error: could not write WordPress test configuration.\n" );
	exit( 1 );
}
PHP
elif grep -Eq "require(_once)?[[:space:]]+ABSPATH[[:space:]]*\.[[:space:]]*['\"]wp-settings.php['\"]" "$WP_TESTS_DIR/wp-tests-config.php"; then
  echo "Error: existing wp-tests-config.php loads WordPress prematurely." >&2
  echo "Remove the wp-settings.php require from $WP_TESTS_DIR/wp-tests-config.php and rerun." >&2
  exit 1
fi

if [[ "$SKIP_DB_CREATE" != "true" ]]; then
  if [[ ! "$DB_NAME" =~ ^[a-zA-Z0-9_]+$ ]]; then
    echo "Error: database name must contain only letters, numbers, and underscores." >&2
    exit 1
  fi
  db_args=(--user="$DB_USER")
  if [[ "$DB_HOST" == *:* ]]; then
    db_location="${DB_HOST#*:}"
    if [[ "$db_location" =~ ^[0-9]+$ ]]; then
      db_args+=(--host="${DB_HOST%%:*}" --port="$db_location" --protocol=tcp)
    else
      db_args+=(--socket="$db_location" --protocol=socket)
    fi
  else
    db_args+=(--host="$DB_HOST")
  fi
  echo "Creating test database if needed..."
  MYSQL_PWD="$DB_PASS" mysql "${db_args[@]}" --execute="CREATE DATABASE IF NOT EXISTS \`$DB_NAME\`"
fi

echo "WordPress test environment is ready."
echo "WP_TESTS_DIR=$WP_TESTS_DIR"
