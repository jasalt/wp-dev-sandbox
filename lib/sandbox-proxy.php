<?php
/**
 * Plugin Name: Sandbox proxy
 * Description: Makes WordPress' HTTP requests work through the jail's filtering proxy.
 */
add_filter(
	'http_request_args',
	function ( $args ) {
		$bundle = getenv( 'SSL_CERT_FILE' );
		if ( $bundle ) {
			$args['sslcertificates'] = $bundle;
		}
		// This check needs DNS, which only the proxy has. The proxy limits what
		// can be reached instead.
		if ( getenv( 'HTTPS_PROXY' ) ) {
			$args['reject_unsafe_urls'] = false;
		}
		return $args;
	}
);
