# Sourced by release.sh and the offline test. The caller supplies sparkle(), a
# wrapper for the official CLI with its Keychain account or disposable test key.
write_appcast() {
    local xml="$1" zip="$2" prefix="$3" id="$4" version="$5" build="$6" minimum="$7" attrs
    [[ $id =~ ^[a-zA-Z0-9.-]+$ && $version =~ ^[0-9.]+$ && $build =~ ^[0-9]+$ && $minimum =~ ^[0-9.]+$ ]] || return 1
    [[ $prefix =~ ^https://github\.com/[A-Za-z0-9_./-]+/$ && "$zip" =~ /[A-Za-z0-9_.-]+\.zip$ ]] || return 1
    attrs=$(sparkle sign_update "$zip") || return 1
    cat > "$xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
  <title>TeXwing</title>
  <sparkle:bundleIdentifier>$id</sparkle:bundleIdentifier>
  <item>
    <title>TeXwing $version</title>
    <sparkle:version>$build</sparkle:version>
    <sparkle:shortVersionString>$version</sparkle:shortVersionString>
    <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
    <enclosure url="$prefix${zip##*/}" type="application/octet-stream" $attrs/>
  </item>
</channel>
</rss>
XML
    sparkle sign_update "$xml"
}
