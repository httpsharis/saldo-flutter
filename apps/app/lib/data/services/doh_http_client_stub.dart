import 'package:http/http.dart' as http;

/// Creates the default HTTP client on non-IO platforms such as Web.
http.Client createResilientHttpClient() => http.Client();
