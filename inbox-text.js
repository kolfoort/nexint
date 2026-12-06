// Mail can contain an empty text/plain part alongside a populated HTML alternative.
export async function inboxParsedText(message,parse){const plain=typeof message.text==='string'?message.text.trim():'';if(plain.replace(/[\u200B-\u200D\uFEFF\u00A0]/g,'').trim())return plain.slice(0,300000);if(typeof message.html==='string'&&message.html.trim()){
 const html=message.html.slice(0,1000000),standalone=await parse('MIME-Version: 1.0\r\nContent-Type: text/html; charset=utf-8\r\n\r\n'+html,{skipHtmlToText:false,skipTextToHtml:true,maxHtmlLengthToParse:1000000});
 const text=typeof standalone.text==='string'?standalone.text.trim():'';if(text)return text.slice(0,300000);
 throw Error('HTML message could not be converted to readable text');
 }return '';}
