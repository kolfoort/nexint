// Read-only document totals. No exchange conversion or bank/payment mutations.
export function invoiceReport(invoices,year=''){
 const rows=invoices.filter(i=>['issued','paid','credited'].includes(i.status)&&(!year||i.snapshot?.issue_date?.slice(0,4)===String(year)));
 const totals={};for(const i of rows){const s=i.snapshot,c=i.currency;if(!['EUR','USD','GBP'].includes(c))continue;const net=Number(s.subtotal_cents),vat=Number(s.vat_cents),gross=Number(s.total_cents);if(![net,vat,gross].every(Number.isSafeInteger))throw Error('Invalid invoice amounts');const t=totals[c]??={documents:0,net:0,vat:0,gross:0,credits:0,open:0,paid:0};t.documents++;t.net+=net;t.vat+=vat;t.gross+=gross;if(i.doc_type==='credit')t.credits+=gross;else{if(i.status==='issued')t.open+=gross;if(i.status==='paid')t.paid+=gross;}}
 return {rows,totals};
}
export function reportCSV(rows){const cell=v=>'"'+String(v??'').replace(/^[=+@\-\t\r]/,"'$&").replaceAll('"','""')+'"';return '\ufeff'+[['Number','Issue date','Client','Type','Status','Currency','Net cents','VAT cents','Gross cents'],...rows.map(i=>[i.number,i.snapshot.issue_date,i.snapshot.client?.name,i.doc_type||'invoice',i.status,i.currency,i.snapshot.subtotal_cents,i.snapshot.vat_cents,i.snapshot.total_cents])].map(r=>r.map(cell).join(';')).join('\r\n');}
