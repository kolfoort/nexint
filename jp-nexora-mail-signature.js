import {jpNexoraSignatureText as legacyText} from './mail-signatures-v6.js';
import {emailSignatureLayout} from './email-signature-layout.js?v=20261207-signature-layout1';
export {jpNexoraSignatureText} from './mail-signatures-v6.js';
export const jpNexoraSignatureHTML=emailSignatureLayout({personal:true,email:'jpk@nexint.eu'});
// Version 11 onward: typed identity, preserving the established Nexora details.
export const jpNexoraTypedSignatureHTML=jpNexoraSignatureHTML.replace('<!--JP_HANDWRITTEN_SIGNATURE-->','<div style="font:700 15px/21px Arial,Helvetica,sans-serif;color:#002040;margin:0 0 11px;">J.P. Kolfoort <span style="font-weight:400;">| Director</span></div>');
export const jpNexoraTypedSignatureText=legacyText.replace('Jan Peter Kolfoort','J.P. Kolfoort | Director');
