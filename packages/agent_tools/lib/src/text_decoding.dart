import 'package:agent_core/agent_core.dart';
import 'package:http/http.dart' as http;

String decodeHttpResponse(
  http.Response response, {
  bool? html,
}) =>
    decodeHttpText(
      response.bodyBytes,
      contentType: response.headers['content-type'],
      html: html,
    );
