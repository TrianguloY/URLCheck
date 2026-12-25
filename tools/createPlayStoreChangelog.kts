/**
 * This script will output the latest playstore changelog.
 */
import java.io.File

/* ------------------- settings ------------------- */

val DEFAULT_LOCALE = "en-US"

val fastlane = File("../fastlane/metadata/android")

val versionCode = File(fastlane, "$DEFAULT_LOCALE/changelogs").listFiles()!!.map { it.nameWithoutExtension }.maxBy { it.toInt() }

val defaultChangelog = File(fastlane, "$DEFAULT_LOCALE/changelogs/$versionCode.txt").readText().trim()

listOf(
    "en-US",
    "ar",
    "cs-CZ",
    "de-DE",
    "es-ES",
    "fa",
    "fr-FR",
    "id",
    "it-IT",
    "iw-IL",
    "ja-JP",
    "nl-NL",
    "no-NO",
    "pl-PL",
    "pt-PT",
    "ru-RU",
    "ta-IN",
    "tr-TR",
    "uk",
    "vi",
    "zh-CN",
    "zh-TW",
).joinToString("") { locale ->
    val file = File(fastlane, "$locale/changelogs/$versionCode.txt")
    val content = if (file.exists()) file.readText().trim() else defaultChangelog

    """
<$locale>
$content
</$locale>
    """
}
    .let { println(it) }
