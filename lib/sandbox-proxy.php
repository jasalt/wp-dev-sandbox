<?php
/**
 * Plugin Name: Sandbox proxy
 * Description: Makes WordPress trust the jail's filtering proxy, which it reaches through the environment. WordPress otherwise uses its own certificate list.
 */
add_filter(
	'http_request_args',
	function ( $args ) {
		$bundle = getenv( 'SSL_CERT_FILE' );
		if ( $bundle ) {
			$args['sslcertificates'] = $bundle;
		}
		return $args;
	}
);
