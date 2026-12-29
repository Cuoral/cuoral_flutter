// Ensure this is the first import related to InAppWebView
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cuoral_flutter/cuoral_flutter.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart'; // Other imports can follow
import 'package:permission_handler/permission_handler.dart';

class CuoralWidget extends StatefulWidget {
  final String publicKey;
  final String? firstName;
  final String? lastName;
  final String? email;

  /// Token your server signs with your Cuoral identity secret for a signed-in
  /// user. Shows their tickets and past chats.
  final String? userToken;
  final bool showWidget;

  CuoralWidget({
    super.key,
    required this.publicKey,
    this.showWidget = true,
    this.firstName,
    this.lastName,
    this.email,
    this.userToken,
  }) : assert(publicKey.isNotEmpty, "publicKey must not be empty");

  @override
  State<CuoralWidget> createState() => _CuoralWidgetState();
}

class _CuoralWidgetState extends State<CuoralWidget> {
  InAppWebViewController? _webViewController;
  bool _isLoading = true;
  String? _errorMessage;
  String? _sessionId;
  bool _isRecording = false;
  DateTime? _recordingStartTime;

  @override
  void initState() {
    super.initState();
    if (kDebugMode) {
      print("CuoralWidget: Initializing with publicKey: ${widget.publicKey}");
    }
    _requestPermissions();
  }

  Future<void> _requestPermissions() async {
    await Permission.locationWhenInUse.request();
  }

  @override
  void didUpdateWidget(CuoralWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sign-in or sign-out while the chat is open: load it again with the new token.
    if (oldWidget.userToken != widget.userToken) {
      _webViewController?.loadUrl(
        urlRequest: URLRequest(url: WebUri(_cuoralUri().toString())),
      );
    }
  }

  Uri _cuoralUri() {
    // Get current session ID from Cuoral SDK
    final sessionId = Cuoral.instance.sessionId;
    final userToken = widget.userToken;

    return Uri.parse(
      "https://js.cuoral.com/mobile.html",
    ).replace(
      queryParameters: {
        'auto_start': 'true',
        'key': widget.publicKey,
        'is_mobile': 'true',
        '_t': DateTime.now().millisecondsSinceEpoch.toString(),
        if (sessionId != null) 'cuoral_mobile_session_id': sessionId,
        if (widget.email != null) 'email': widget.email!,
        if (widget.firstName != null) 'first_name': widget.firstName!,
        if (widget.lastName != null) 'last_name': widget.lastName!,
      },
      // The token goes in the URL fragment, which never leaves the device.
      fragment:
          userToken != null && userToken.isNotEmpty
              ? 'user_token=${Uri.encodeQueryComponent(userToken)}'
              : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showWidget) return const SizedBox();

    final Uri cuoralUri = _cuoralUri();

    return Stack(
      children: [
        if (_errorMessage != null)
          Center(
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.red),
              textAlign: TextAlign.center,
            ),
          )
        else
          SizedBox(
            width: MediaQuery.of(context).size.width,
            height: MediaQuery.of(context).size.height,
            child: InAppWebView(
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<VerticalDragGestureRecognizer>(
                  () => VerticalDragGestureRecognizer(),
                ),
                Factory<HorizontalDragGestureRecognizer>(
                  () => HorizontalDragGestureRecognizer(),
                ),
              },
              initialUrlRequest: URLRequest(url: WebUri(cuoralUri.toString())),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                transparentBackground: true,
                useHybridComposition: true, // Android
                allowsInlineMediaPlayback: true, // iOS
                mediaPlaybackRequiresUserGesture: false,
                domStorageEnabled: true,
                databaseEnabled: true,
                supportZoom: false,
                builtInZoomControls: false,
                displayZoomControls: false,
                minimumZoomScale: 1.0,
                maximumZoomScale: 1.0,
                // Performance optimizations
                cacheEnabled: true,
                cacheMode: CacheMode.LOAD_DEFAULT,
                incognito: false,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
                // iOS Specific Security Relaxations
                isFraudulentWebsiteWarningEnabled: false,
                allowsLinkPreview: true,
                // Required for modern web apps on iOS to make network requests
                javaScriptCanOpenWindowsAutomatically: true,
                isInspectable: kDebugMode,
              ),
              onWebViewCreated: (controller) {
                _webViewController = controller;
                if (kDebugMode) {
                  print("CuoralWidget: WebView created successfully");
                }
                // Handler for setting session ID from WebView
                controller.addJavaScriptHandler(
                  handlerName: 'setSessionId',
                  callback: (args) {
                    setState(() {
                      _sessionId = args.first;
                    });
                  },
                );

                // Handler for native bridge messages from widget.js
                controller.addJavaScriptHandler(
                  handlerName: 'cuoralBridge',
                  callback: (args) async {
                    if (args.isEmpty) return null;

                    final message = args[0];
                    if (message is! Map) return null;

                    final type = message['type'];

                    if (type == 'CUORAL_START_RECORDING') {
                      // Start native screen recording
                      try {
                        final sessionId = message['sessionId'] ?? _sessionId;

                        // Don't start if already recording - this prevents the widget from
                        // calling START twice (once when user clicks, once when it receives STARTED message)
                        if (_isRecording) {
                          // Still notify widget that we're already recording
                          await controller.evaluateJavascript(
                            source: '''
                            if (window.handleCuoralNativeMessage) {
                              window.handleCuoralNativeMessage({
                                type: 'CUORAL_RECORDING_STARTED',
                                sessionId: '$sessionId',
                                timestamp: Date.now()
                              });
                            }
                          ''',
                          );
                          return null;
                        }

                        // Mark as recording BEFORE starting to prevent race condition
                        setState(() {
                          _isRecording = true;
                          _recordingStartTime = DateTime.now();
                        });

                        final success = await CuoralPlatform.instance
                            .startRecording(withAudio: true);

                        if (success) {
                          // Notify WebView that recording started
                          await controller.evaluateJavascript(
                            source: '''
                            if (window.handleCuoralNativeMessage) {
                              window.handleCuoralNativeMessage({
                                type: 'CUORAL_RECORDING_STARTED',
                                sessionId: '$sessionId',
                                timestamp: Date.now()
                              });
                            }
                          ''',
                          );
                        } else {
                          // Reset state on failure
                          setState(() {
                            _isRecording = false;
                            _recordingStartTime = null;
                          });

                          // Notify WebView of error
                          await controller.evaluateJavascript(
                            source: '''
                            if (window.handleCuoralNativeMessage) {
                              window.handleCuoralNativeMessage({
                                type: 'CUORAL_RECORDING_ERROR',
                                error: 'Failed to start recording - permission may be denied'
                              });
                            }
                          ''',
                          );
                        }
                      } catch (e) {
                        // Reset state on exception
                        setState(() {
                          _isRecording = false;
                          _recordingStartTime = null;
                        });

                        await controller.evaluateJavascript(
                          source: '''
                          if (window.handleCuoralNativeMessage) {
                            window.handleCuoralNativeMessage({
                              type: 'CUORAL_RECORDING_ERROR',
                              error: 'Exception: $e'
                            });
                          }
                        ''',
                        );
                      }
                    } else if (type == 'CUORAL_STOP_RECORDING') {
                      // Stop native screen recording
                      try {
                        // Only stop if we're actually recording
                        if (!_isRecording) {
                          return null;
                        }

                        // Check if minimum recording duration (2 seconds) has passed
                        // This ensures frames are captured
                        if (_recordingStartTime != null) {
                          final duration = DateTime.now().difference(
                            _recordingStartTime!,
                          );
                          if (duration.inMilliseconds < 2000) {
                            // Wait for minimum duration
                            await Future.delayed(
                              Duration(
                                milliseconds: 2000 - duration.inMilliseconds,
                              ),
                            );
                          }
                        }

                        final filePath =
                            await CuoralPlatform.instance.stopRecording();

                        // Reset recording state
                        setState(() {
                          _isRecording = false;
                          _recordingStartTime = null;
                        });

                        if (filePath != null && filePath.isNotEmpty) {
                          // Wait for the file to be fully written (iOS needs time to finalize)
                          // Retry up to 10 times with 500ms delays
                          File? videoFile;
                          int retries = 0;
                          const maxRetries = 10;

                          while (retries < maxRetries) {
                            final file = File(filePath);
                            if (await file.exists()) {
                              final fileSize = await file.length();

                              if (fileSize > 0) {
                                videoFile = file;
                                break;
                              }
                            }

                            retries++;
                            if (retries < maxRetries) {
                              await Future.delayed(
                                const Duration(milliseconds: 500),
                              );
                            }
                          }

                          if (videoFile != null) {
                            try {
                              final bytes = await videoFile.readAsBytes();
                              final base64Video = base64Encode(bytes);
                              final fileName = filePath.split('/').last;

                              // Send CUORAL_RECORDING_COMPLETED with video data
                              await controller.evaluateJavascript(
                                source: '''
                                if (window.handleCuoralNativeMessage) {
                                  window.handleCuoralNativeMessage({
                                    type: 'CUORAL_RECORDING_COMPLETED',
                                    videoData: 'data:video/mp4;base64,$base64Video',
                                    fileName: '$fileName',
                                    filePath: '$filePath'
                                  });
                                }
                              ''',
                              );
                            } catch (e) {
                              await controller.evaluateJavascript(
                                source: '''
                                if (window.handleCuoralNativeMessage) {
                                  window.handleCuoralNativeMessage({
                                    type: 'CUORAL_RECORDING_ERROR',
                                    error: 'Failed to read video file: $e'
                                  });
                                }
                              ''',
                              );
                            }
                          } else {
                            await controller.evaluateJavascript(
                              source: '''
                              if (window.handleCuoralNativeMessage) {
                                window.handleCuoralNativeMessage({
                                  type: 'CUORAL_RECORDING_ERROR',
                                  error: 'Video file is empty or not ready'
                                });
                              }
                            ''',
                            );
                          }
                        } else {
                          await controller.evaluateJavascript(
                            source: '''
                            if (window.handleCuoralNativeMessage) {
                              window.handleCuoralNativeMessage({
                                type: 'CUORAL_RECORDING_ERROR',
                                error: 'Failed to stop recording - no file path returned. Check device logs for details.'
                              });
                            }
                          ''',
                          );
                        }
                      } catch (e) {
                        // Reset state on exception
                        setState(() {
                          _isRecording = false;
                          _recordingStartTime = null;
                        });

                        // Extract meaningful error message
                        String errorMessage = e.toString();
                        if (errorMessage.contains('Recording error:')) {
                          errorMessage = errorMessage.replaceFirst(
                            'Exception: Recording error:',
                            '',
                          );
                        }

                        await controller.evaluateJavascript(
                          source: '''
                          if (window.handleCuoralNativeMessage) {
                            window.handleCuoralNativeMessage({
                              type: 'CUORAL_RECORDING_ERROR',
                              error: 'Recording failed: $errorMessage'
                            });
                          }
                        ''',
                        );
                      }
                    }

                    return null;
                  },
                );
              },
              onLoadStart: (controller, url) {
                if (kDebugMode) {
                  print("CuoralWidget: Started loading URL: $url");
                }
                setState(() {
                  _isLoading = true;
                  _errorMessage = null;
                });
              },
              onLoadStop: (controller, url) async {
                if (kDebugMode) {
                  print("CuoralWidget: Finished loading URL: $url");
                }
                // Inject getSessionId function into the page
                try {
                  await controller.evaluateJavascript(
                    source: '''
                    window.getSessionId = function() {
                      return window.__cuoral_session_id || null;
                    };
                    null; // Return null to prevent iOS WKWebView "unsupported type" error
                  ''',
                  );
                } catch (e) {
                  // Fail silently
                }

                // Execute JavaScript to get the session ID
                try {
                  final result = await controller.evaluateJavascript(
                    source:
                        'window.__cuoral_session_id ? String(window.__cuoral_session_id) : null',
                  );
                  if (result != null && result is String) {
                    _sessionId = result;
                  }
                } catch (e) {
                  if (kDebugMode) {
                    print("CuoralWidget: Error evaluating JavaScript: $e");
                  }
                  // Fail silently
                }

                // Always hide the loading spinner when the page finishes loading,
                // even if the JavaScript evaluation above fails.
                if (mounted) {
                  setState(() {
                    _isLoading = false;
                  });
                }
              },
              onLoadError: (controller, url, code, message) {
                if (kDebugMode) {
                  print(
                    "CuoralWidget: Load Error: $message (Code: $code) for URL: $url",
                  );
                }
                // Ignore harmless iOS WebKit errors like "Plug-in handled load" (code 204)
                // or cancelled requests (code -999)
                if (message.contains('Plug-in handled load') ||
                    message.contains('code=204') ||
                    code == -999) {
                  return;
                }

                setState(() {
                  _isLoading = false;
                  _errorMessage =
                      "Error loading Cuoral widget: $message (Code: $code)";
                });
              },
              onReceivedHttpError: (controller, request, response) {
                if (kDebugMode) {
                  print(
                    "CuoralWidget: HTTP Error: ${response.statusCode} for URL: ${request.url}",
                  );
                }
                // Only show error if the main frame (the actual widget HTML) fails to load.
                // Ignore HTTP errors for background assets (like a 404 for an image or tracking pixel)
                if (request.isForMainFrame == true) {
                  setState(() {
                    _isLoading = false;
                    _errorMessage =
                        "HTTP Error loading Cuoral widget: ${response.statusCode} - ${response.reasonPhrase}";
                  });
                }
              },
              onReceivedServerTrustAuthRequest: (controller, challenge) async {
                // iOS WKWebView sometimes blocks WebSockets (wss://) or APIs if it thinks
                // the certificate is implicitly trusted but lacks "explicit user intent".
                // We must explicitly tell iOS to proceed for Cuoral domains.
                final host = challenge.protectionSpace.host;
                if (host.contains('cuoral.com')) {
                  return ServerTrustAuthResponse(
                    action: ServerTrustAuthResponseAction.PROCEED,
                  );
                }
                // Return null to perform default handling for all other domains (like svgrepo.com).
                return null;
              },
              onPermissionRequest: (controller, request) async {
                if (request.resources.contains(
                  PermissionResourceType.GEOLOCATION,
                )) {
                  return Future.value(
                    PermissionRequestResponse(
                          resources: [
                            PermissionResourceType.GEOLOCATION.toString(),
                          ],
                          action: PermissionRequestResponseAction.GRANT,
                        )
                        as FutureOr<PermissionResponse?>?,
                  );
                }
                return Future.value(
                  PermissionRequestResponse(
                        resources:
                            request.resources
                                .map((resource) => resource.toString())
                                .toList(),
                        action: PermissionRequestResponseAction.DENY,
                      )
                      as FutureOr<PermissionResponse?>?,
                );
              },
              onConsoleMessage: (controller, consoleMessage) {
                if (kDebugMode) {
                  print("Cuoral Widget Console: ${consoleMessage.message}");
                }
              },
              onJsPrompt: (controller, jsPromptRequest) async {
                return JsPromptResponse(message: '');
              },
              onGeolocationPermissionsShowPrompt: (controller, origin) async {
                // No change here, as the syntax is correct.
                // If it's still failing, it points to deeper environmental issues.
                return Future.value(
                  GeolocationPermissionShowPromptResponse(
                    origin: origin,
                    allow: true,
                    retain: true,
                  ),
                );
              },
            ),
          ),
        if (_isLoading)
          Container(
            color: Colors.white.withOpacity(1),
            child: const Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}
