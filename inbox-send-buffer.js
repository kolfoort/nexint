// Inspect MIME headers without decoding the attachment body into a JS string.
export function inboxSendBuffer(raw,{Buffer,stripHeaders}){
 const message=Buffer.isBuffer(raw)?raw:Buffer.from(raw);
 const at=message.indexOf('\r\n\r\n');
 if(at<0||at>262144)throw Error('Invalid MIME headers');
 const header=message.subarray(0,at+4).toString('latin1');
 const clean=stripHeaders(header);
 if(clean===header)return message;
 return Buffer.concat([Buffer.from(clean,'latin1'),message.subarray(at+4)]);
}
