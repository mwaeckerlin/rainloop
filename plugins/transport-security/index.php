<?php

/**
 * Show the transport encryption recorded for the last connection to
 * the receiving mail server in SnappyMail's message view.
 *
 * The mailservice MX stamps a machine-readable `X-Transport-Security`
 * header on every incoming mail (rspamd, from the postfix TLS session):
 *   TLSv1.3 (cipher …)  — encrypted with a modern protocol
 *   TLSv1.0 / TLSv1.1   — obsolete protocol
 *   none                — the sender delivered in the clear
 *
 * The plugin reads the opened message's stored header through IMAP.
 * message.js shows red for cleartext, orange for an obsolete TLS
 * version or missing metadata, and no banner for TLS 1.2+.
 * The header describes one connection, not the message's entire route.
 * Imported messages can lack this MX-generated metadata.
 */

use RainLoop\Plugins\AbstractPlugin;

class TransportSecurityPlugin extends AbstractPlugin
{
	const
		NAME        = 'Transport Security',
		AUTHOR      = 'Marc Wäckerlin',
		URL         = 'https://mwaeckerlin.ch',
		VERSION     = '1.0',
		RELEASE     = '2026-07-20',
		REQUIRED    = '2.28.0',
		CATEGORY    = 'Security',
		LICENSE     = 'GPL-3.0',
		DESCRIPTION = 'Shows transport encryption recorded for the last connection to this mail server.';

	public function Init(): void
	{
		$this->addCss('style.css');
		$this->addJs('message.js');
		$this->addJsonHook('TransportSecurity', 'DoTransportSecurity');
	}

	/**
	 * Returns the X-Transport-Security header of one message.
	 * Request params: Folder (string), Uid (string/int).
	 * Response: { value: "<header or empty>" }.
	 */
	public function DoTransportSecurity(): array
	{
		$sFolder = $this->jsonParam('Folder', '');
		$sUid    = (string) $this->jsonParam('Uid', '');
		$sValue  = '';

		if (\strlen($sFolder) && \strlen($sUid) && \ctype_digit($sUid)) {
			$oActions    = \RainLoop\Api::Actions();
			$oAccount    = $oActions->getAccountFromToken();
			// the login state belongs to the IMAP client: SnappyMail 3
			// dropped IsLoggined() from MailClient
			$oImap = $oActions->ImapClient();
			if (!$oImap->IsLoggined()) {
				$oAccount->ImapConnectAndLogin(
					$oActions->Plugins(),
					$oImap,
					$oActions->Config()
				);
			}
			$oImap->FolderSelect($sFolder);
			// Fetch just the one header (BODY.PEEK — never sets \Seen).
			$aFetch = $oImap->Fetch(
				[\MailSo\Imap\Enumerations\FetchType::BODY_HEADER_PEEK],
				$sUid,
				true
			);
			foreach ($aFetch as $oResponse) {
				$sHeaders = $oResponse->GetFetchValue(
					\MailSo\Imap\Enumerations\FetchType::BODY_HEADER
				);
				if (\is_string($sHeaders) &&
					\preg_match('/^X-Transport-Security:[ \t]*([^\r\n]*)/im', $sHeaders, $m)) {
					$sValue = \trim($m[1]);
					break;
				}
			}
		}

		return $this->jsonResponse(__FUNCTION__, ['value' => $sValue]);
	}
}
