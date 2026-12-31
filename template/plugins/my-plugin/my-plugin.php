<?php
/**
 * Plugin Name: My Plugin
 * Version: 0.1.0
 */

defined( 'ABSPATH' ) || exit;

add_action( 'wp_footer', function () {
	echo "<!-- my-plugin is active -->\n";
} );
