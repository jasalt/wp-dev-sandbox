<?php
// Added to the test site's plugin by site.sh. Runs in the site's jail through
// /?jail_check=NAME, and in WP-CLI's jail through `wp eval`.
function jail_check( $name ) {
	switch ( $name ) {
		case 'self-request':
			$response = wp_remote_get( home_url() );
			return wp_remote_retrieve_response_code( $response ) === 200;
		case 'blocked-domain':
			$response = wp_safe_remote_get( 'https://example.com/' );
			return is_wp_error( $response ) && str_contains( $response->get_error_message(), '403' );
		case 'direct-connection':
			return ! @stream_socket_client( 'tcp://1.1.1.1:443', $code, $error, 5 );
		case 'read-only-flake':
			// PHP-FPM doesn't run in the project root, so use full paths.
			foreach ( array( 'flake.nix', 'flake.lock' ) as $file ) {
				$path = dirname( ABSPATH ) . "/$file";
				if ( ! is_file( $path ) || @fopen( $path, 'a' ) ) {
					return false;
				}
			}
			return true;
	}
	return false;
}

add_action(
	'init',
	function () {
		if ( isset( $_GET['jail_check'] ) ) {
			exit( jail_check( $_GET['jail_check'] ) ? 'ok' : 'failed' );
		}
	}
);
