<?php
/**
 * WordPress integration test bootstrap.
 */

$_tests_dir = getenv( 'WP_TESTS_DIR' );

if ( ! $_tests_dir ) {
	$_tests_dir = '/tmp/wordpress-tests-lib';
}

define( 'WP_TESTS_PHPUNIT_POLYFILLS_PATH', dirname( __DIR__, 2 ) . '/vendor/yoast/phpunit-polyfills' );

if ( ! file_exists( $_tests_dir . '/includes/functions.php' ) ) {
	fwrite( STDERR, "Missing WordPress test library. Set WP_TESTS_DIR or run scripts/install-wp-tests.sh.\n" );
	exit( 1 );
}

$wp_tests_bootstrapped = false;
register_shutdown_function(
	static function () use ( &$wp_tests_bootstrapped ) {
		if ( ! $wp_tests_bootstrapped ) {
			fwrite( STDERR, "WordPress integration bootstrap did not complete.\n" );
			exit( 1 );
		}
	}
);

require_once $_tests_dir . '/includes/functions.php';

/**
 * Load the plugin under test.
 */
function _manually_load_pdfjs_plugin() {
	require dirname( __DIR__, 2 ) . '/pdfjs-viewer.php';
}

tests_add_filter( 'muplugins_loaded', '_manually_load_pdfjs_plugin' );

require $_tests_dir . '/includes/bootstrap.php';
$wp_tests_bootstrapped = true;
