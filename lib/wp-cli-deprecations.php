<?php
// Hides known PHP 8.5 deprecations in WP-CLI 2.12's own code. Loaded with
// auto_prepend_file, because they start before WordPress loads mu-plugins.
set_error_handler(
	function ( $type, $message, $file ) {
		$known = array(
			'Using null as an array offset is deprecated',
			'Case statements followed by a semicolon (;) are deprecated',
		);
		if ( str_starts_with( $file, 'phar://' ) && str_contains( $file, '/wp-cli.phar/' ) ) {
			foreach ( $known as $text ) {
				if ( str_starts_with( $message, $text ) ) {
					return true;
				}
			}
		}
		return false; // PHP handles everything else as usual.
	},
	E_DEPRECATED
);
