package com.youssef.tuto14.android

import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.URL
import java.nio.charset.StandardCharsets

/**
 * Synchronisation LOCALE (LAN) uniquement : ServerSocket + HttpURLConnection.
 *
 * - canal dédié "com.youssef.tuto14/lansync", aucun autre plugin ne l'utilise ;
 * - jeton partagé via l'en-tête X-TGC-Token ;
 * - corps limité à 2 Mo, timeouts sur toutes les opérations réseau ;
 * - seules les adresses IPv4 privées sont contactées (aucun accès Internet) ;
 * - le serveur ne sert que la charge utile fournie par Dart (réglages,
 *   profils, historique) : aucun fichier n'est lu ni écrit ici.
 */
class LanSyncPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        private const val TAG = "TGC-LanSync"
        private const val CHANNEL = "com.youssef.tuto14/lansync"
        private const val MAX_BODY = 2 * 1024 * 1024
        private const val TIMEOUT_MS = 8_000
        private const val SERVER_TIMEOUT_MS = 15_000
    }

    private var channel: MethodChannel? = null
    private var serverSocket: ServerSocket? = null
    private var acceptThread: Thread? = null
    @Volatile private var running = false
    @Volatile private var token = ""
    @Volatile private var servedPayload = "{}"

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        stopServer()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "startServer" -> startServer(
                    call.argument<Int>("port"),
                    call.argument<String>("token"),
                    result,
                )
                "stopServer" -> {
                    stopServer()
                    result.success(true)
                }
                "getLocalIp" -> result.success(getLocalIp())
                "setLocalPayload" -> {
                    val payload = call.argument<String>("payloadJson") ?: ""
                    if (payload.toByteArray(StandardCharsets.UTF_8).size > MAX_BODY) {
                        result.error("TOO_LARGE", "Données locales trop volumineuses (2 Mo max).", null)
                    } else {
                        servedPayload = payload
                        result.success(true)
                    }
                }
                "pull" -> pull(
                    call.argument<String>("ip"),
                    call.argument<Int>("port"),
                    call.argument<String>("token"),
                    result,
                )
                "push" -> push(
                    call.argument<String>("ip"),
                    call.argument<Int>("port"),
                    call.argument<String>("token"),
                    call.argument<String>("payloadJson"),
                    result,
                )
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            Log.e(TAG, "onMethodCall: ${e.message}")
            result.error("LAN_ERROR", e.message ?: "Erreur LAN.", null)
        }
    }

    private fun validPort(port: Int?): Boolean = port != null && port in 1024..65535

    private fun validToken(value: String?): Boolean =
        value != null && value.trim().length in 8..128

    /** Accepte uniquement des IPv4 littérales privées (ou la boucle locale). */
    private fun isLanAddress(raw: String?): Boolean {
        if (raw == null) return false
        val value = raw.trim()
        if (value.isEmpty() || value.length > 45) return false
        if (value == "127.0.0.1") return true
        val parts = value.split('.')
        if (parts.size != 4) return false
        val octets = parts.map { it.toIntOrNull() ?: return false }
        if (octets.any { it < 0 || it > 255 }) return false
        if (octets[0] == 10) return true
        if (octets[0] == 172 && octets[1] in 16..31) return true
        if (octets[0] == 192 && octets[1] == 168) return true
        if (octets[0] == 169 && octets[1] == 254) return true
        return false
    }

    private fun startServer(port: Int?, tokenArg: String?, result: MethodChannel.Result) {
        if (!validPort(port) || !validToken(tokenArg)) {
            result.error("INVALID_ARGUMENT", "Port ou jeton invalide.", null)
            return
        }
        if (running) {
            result.error("ALREADY_RUNNING", "Le serveur LAN est déjà actif.", null)
            return
        }
        val socket = try {
            ServerSocket(port!!)
        } catch (e: Exception) {
            result.error("BIND_FAILED", e.message ?: "Port indisponible.", null)
            return
        }
        socket.reuseAddress = true
        socket.soTimeout = SERVER_TIMEOUT_MS
        serverSocket = socket
        token = tokenArg!!.trim()
        running = true
        val thread = Thread {
            while (running && !socket.isClosed) {
                try {
                    val client = socket.accept()
                    client.soTimeout = SERVER_TIMEOUT_MS
                    Thread { handleClient(client) }.apply { isDaemon = true }.start()
                } catch (e: SocketTimeoutException) {
                    continue
                } catch (e: Exception) {
                    if (running) Log.e(TAG, "accept: ${e.message}")
                    break
                }
            }
        }
        thread.isDaemon = true
        acceptThread = thread
        thread.start()
        result.success(true)
    }

    private fun stopServer() {
        running = false
        try {
            serverSocket?.close()
        } catch (e: Exception) {
            Log.e(TAG, "stopServer: ${e.message}")
        }
        serverSocket = null
        acceptThread?.interrupt()
        acceptThread = null
    }

    private fun getLocalIp(): String {
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            if (interfaces != null) {
                for (iface in interfaces) {
                    for (address in iface.inetAddresses) {
                        if (address is Inet4Address && !address.isLoopbackAddress &&
                            address.isSiteLocalAddress
                        ) {
                            return address.hostAddress ?: ""
                        }
                    }
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "getLocalIp: ${e.message}")
        }
        return "127.0.0.1"
    }

    private fun handleClient(client: Socket) {
        try {
            val reader = BufferedReader(
                InputStreamReader(client.getInputStream(), StandardCharsets.UTF_8),
            )
            val requestLine = reader.readLine() ?: return
            val method = requestLine.split(" ").firstOrNull() ?: ""
            var contentLength = 0
            var providedToken = ""
            var header = reader.readLine()
            while (header != null && header.isNotEmpty()) {
                val index = header.indexOf(':')
                if (index > 0) {
                    val name = header.substring(0, index).trim().lowercase()
                    val value = header.substring(index + 1).trim()
                    when (name) {
                        "content-length" -> contentLength = value.toIntOrNull() ?: -1
                        "x-tgc-token" -> providedToken = value
                    }
                }
                header = reader.readLine()
            }

            if (providedToken != token) {
                respond(client, 401, "{\"error\":\"unauthorized\"}")
                return
            }
            if (contentLength < 0 || contentLength > MAX_BODY) {
                respond(client, 413, "{\"error\":\"too_large\"}")
                return
            }
            when (method) {
                "GET" -> respond(client, 200, servedPayload)
                "POST" -> {
                    val chars = CharArray(contentLength)
                    var read = 0
                    while (read < contentLength) {
                        val count = reader.read(chars, read, contentLength - read)
                        if (count < 0) break
                        read += count
                    }
                    if (read <= 0) {
                        respond(client, 400, "{\"error\":\"empty_body\"}")
                    } else {
                        servedPayload = String(chars, 0, read)
                        respond(client, 200, "{\"ok\":true}")
                    }
                }
                else -> respond(client, 405, "{\"error\":\"method_not_allowed\"}")
            }
        } catch (e: Exception) {
            Log.e(TAG, "handleClient: ${e.message}")
        } finally {
            try {
                client.close()
            } catch (e: Exception) {
                Log.e(TAG, "closeClient: ${e.message}")
            }
        }
    }

    private fun respond(socket: Socket, code: Int, body: String) {
        val bytes = body.toByteArray(StandardCharsets.UTF_8)
        val status = when (code) {
            200 -> "OK"
            400 -> "Bad Request"
            401 -> "Unauthorized"
            405 -> "Method Not Allowed"
            413 -> "Payload Too Large"
            else -> "Error"
        }
        val head = "HTTP/1.1 $code $status\r\n" +
            "Content-Type: application/json; charset=utf-8\r\n" +
            "Content-Length: ${bytes.size}\r\n" +
            "Cache-Control: no-store\r\n" +
            "Connection: close\r\n\r\n"
        val out = socket.getOutputStream()
        out.write(head.toByteArray(StandardCharsets.UTF_8))
        out.write(bytes)
        out.flush()
    }

    private fun readLimited(connection: HttpURLConnection, code: Int): String {
        val stream = if (code in 200..299) connection.inputStream else connection.errorStream
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        var total = 0
        try {
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                total += count
                if (total > MAX_BODY) throw IllegalStateException("Réponse trop volumineuse (2 Mo max).")
                output.write(buffer, 0, count)
            }
        } finally {
            stream.close()
        }
        return String(output.toByteArray(), StandardCharsets.UTF_8)
    }

    private fun connect(ip: String, port: Int, token: String): HttpURLConnection {
        val connection = URL("http://$ip:$port/").openConnection() as HttpURLConnection
        connection.requestMethod = "GET"
        connection.connectTimeout = TIMEOUT_MS
        connection.readTimeout = TIMEOUT_MS
        connection.setRequestProperty("X-TGC-Token", token)
        connection.instanceFollowRedirects = false
        connection.useCaches = false
        return connection
    }

    private fun pull(ip: String?, port: Int?, tokenArg: String?, result: MethodChannel.Result) {
        if (!isLanAddress(ip) || !validPort(port) || !validToken(tokenArg)) {
            result.error("INVALID_ARGUMENT", "Cible LAN, port ou jeton invalide.", null)
            return
        }
        var connection: HttpURLConnection? = null
        try {
            connection = connect(ip!!, port!!, tokenArg!!.trim())
            val code = connection.responseCode
            val body = readLimited(connection, code)
            if (code !in 200..299) {
                result.error("HTTP_$code", body.ifEmpty { "Récupération refusée." }, null)
            } else {
                result.success(body)
            }
        } catch (e: Exception) {
            Log.e(TAG, "pull: ${e.message}")
            result.error("PULL_FAILED", e.message ?: "Récupération impossible.", null)
        } finally {
            connection?.disconnect()
        }
    }

    private fun push(
        ip: String?,
        port: Int?,
        tokenArg: String?,
        payloadJson: String?,
        result: MethodChannel.Result,
    ) {
        if (!isLanAddress(ip) || !validPort(port) || !validToken(tokenArg)) {
            result.error("INVALID_ARGUMENT", "Cible LAN, port ou jeton invalide.", null)
            return
        }
        val bytes = (payloadJson ?: "").toByteArray(StandardCharsets.UTF_8)
        if (bytes.isEmpty() || bytes.size > MAX_BODY) {
            result.error("TOO_LARGE", "Charge utile vide ou supérieure à 2 Mo.", null)
            return
        }
        var connection: HttpURLConnection? = null
        try {
            connection = connect(ip!!, port!!, tokenArg!!.trim())
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setFixedLengthStreamingMode(bytes.size)
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            connection.outputStream.use { it.write(bytes) }
            val code = connection.responseCode
            val body = readLimited(connection, code)
            if (code !in 200..299) {
                result.error("HTTP_$code", body.ifEmpty { "Envoi refusé." }, null)
            } else {
                result.success(true)
            }
        } catch (e: Exception) {
            Log.e(TAG, "push: ${e.message}")
            result.error("PUSH_FAILED", e.message ?: "Envoi impossible.", null)
        } finally {
            connection?.disconnect()
        }
    }
}
