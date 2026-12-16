package com.example.lan_audio_android_mvp

import java.net.URLEncoder

/**
 * Builds a public GitHub draft from app-owned metadata. The Flutter bridge
 * never supplies a full URL, free text or any network information.
 */
internal object QuickIssueReportContract {
    private const val side = "Android receiver"
    private const val destination = "https://github.com/MengBad/lan-audio/issues/new"
    private val categories = setOf("DISCOVERY", "CONNECTION", "AUDIO", "STARTUP", "OTHER")
    private val appVersionShape = Regex("""v?[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}(?:-rc\.[0-9]{1,4})?""")
    private val osReleaseShape = Regex("""[0-9]{1,3}(?:\.[0-9]{1,3}){0,2}""")

    data class Metadata(private val appVersion: String, private val osVersion: String) {
        fun toMap(): Map<String, String> = mapOf("appVersion" to appVersion, "osVersion" to osVersion)
    }

    fun metadata(appVersion: String, osRelease: String, sdk: Int): Metadata {
        val safeApp = appVersion.takeIf(appVersionShape::matches) ?: "Unknown"
        val sdkLabel = "API " + sdk
        val os = if (osReleaseShape.matches(osRelease)) {
            "Android " + osRelease + " (" + sdkLabel + ")"
        } else {
            "Android " + sdkLabel
        }
        return Metadata(safeApp, os)
    }

    fun draftUrl(category: String?, metadata: Metadata): String? {
        if (category == null || category !in categories) return null
        val preview = metadata.toMap()
        val fields = mapOf(
            "template" to "quick-report.yml",
            "title" to "[$side] $category",
            "receiver-sender" to side,
            "app-version" to preview.getValue("appVersion"),
            "os-version" to preview.getValue("osVersion"),
            "error-code" to category,
        )
        val query = fields.entries.joinToString("&") {
            it.key + "=" + URLEncoder.encode(it.value, "UTF-8")
        }
        return "$destination?$query"
    }
}
