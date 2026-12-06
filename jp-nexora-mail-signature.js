import {inboxSignatureHTML,inboxSignatureText} from './inbox-signature.js?v=20261206-jpk-personal1';
export const jpNexoraSignatureHTML=inboxSignatureHTML
 .replace('\nNexora International\n','\n<!--JP_HANDWRITTEN_SIGNATURE-->\n')
 .replace(/<div style="font-size:10px;line-height:15px;letter-spacing:1.3px;color:#9A762D;margin:2px 0 11px;">\s*NEXA · AI Assistant\s*<\/div>/,'').replaceAll('info@nexint.eu','jpk@nexint.eu')
 .replace(/<tr>\s*<td[^>]*>E-mail/, '<tr><td style="padding:0 8px 0 0;font-weight:bold;color:#002040">Mobile</td><td style="padding:0">+31 (0)6 2551 8934</td></tr><tr><td style="padding:0 8px 0 0;font-weight:bold;color:#002040">E-mail');
export const jpNexoraSignatureText=inboxSignatureText.replace('Nexora International\nNEXA · AI Assistant','Jan Peter Kolfoort').replaceAll('info@nexint.eu','jpk@nexint.eu').replace('E-mail\n','Mobile\n+31 (0)6 2551 8934\nE-mail\n');
