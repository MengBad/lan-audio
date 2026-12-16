package com.example.lan_audio_android_mvp

import java.net.URI
import java.net.URLDecoder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class QuickIssueReportContractTest {
    private fun fields(url: String): Map<String, String> =
        URI(url).rawQuery.split('&').associate { pair ->
            pair.substringBefore('=') to URLDecoder.decode(pair.substringAfter('='), "UTF-8")
        }

    @Test
    fun onlyFixedPublicFieldsAndDestinationAreUsed() {
        val info = QuickIssueReportContract.metadata("2.0.1", "14", 34)
        val draft = requireNotNull(QuickIssueReportContract.draftUrl("DISCOVERY", info))
        val uri = URI(draft)
        assertEquals("https", uri.scheme)
        assertEquals("github.com", uri.authority)
        assertEquals("/MengBad/lan-audio/issues/new", uri.path)
        assertNull(uri.fragment)
        assertEquals(
            mapOf(
                "template" to "quick-report.yml",
                "title" to "[Android receiver] DISCOVERY",
                "receiver-sender" to "Android receiver",
                "app-version" to "2.0.1",
                "os-version" to "Android 14 (API 34)",
                "error-code" to "DISCOVERY",
            ),
            fields(draft),
        )
    }

    @Test
    fun unrecognizedCategoryAndPrivateMetadataCannotGoOut() {
        val info = QuickIssueReportContract.metadata("2.0.1&token=dummy", "local-wifi-name", 34)
        assertNull(QuickIssueReportContract.draftUrl("OTHER&body=private", info))
        assertNull(QuickIssueReportContract.draftUrl(null, info))
        val draft = requireNotNull(QuickIssueReportContract.draftUrl("OTHER", info))
        assertEquals("Unknown", fields(draft)["app-version"])
        assertEquals("Android API 34", fields(draft)["os-version"])
        assertFalse(draft.contains("dummy") || draft.contains("local-wifi-name"))
    }
}
