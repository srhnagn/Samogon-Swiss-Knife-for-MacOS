# Security Policy

Thanks for helping keep Samogon and its users safe.

## Zero-Trust & Air-Gapped Verification

Samogon enforces a strict Zero-Trust security model:
1. **Air-Gapped Design:** Samogon does not include network libraries (`URLSession`, `CFNetwork`, `NSURLConnection`, or raw sockets).
2. **Local Processing:** Screen capture analysis (Vision OCR and translational registration) executes entirely on local GPU/Neural Engine cores.
3. **Auditability:** You can verify air-gapping on any build using:
   ```sh
   nm -u /Applications/Samogon.app/Contents/MacOS/Samogon | grep -i -E "URLSession|CFNetwork|socket"
   lsof -nP -i -a -p $(pgrep -x Samogon)
   ```

## Reporting a Security Issue

If you discover a security concern or privilege vulnerability, please report it privately via GitHub Security Advisories:
- **[Report a vulnerability](https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS/security/advisories/new)**
