(() => {
const steps=[
 ['LOI / BCL','YOUR REQUEST','Emma receives your LOI / BCL and forwards the documents to JP for assessment.','Your enquiry','JP’s assessment'],
 ['Cargo requirements','COMMERCIAL REVIEW','Product, quantity, ports and timing shape a clear requirement for your voyage.','Cargo details','Voyage requirement'],
 ['Vessel selection','THE RIGHT FIT','Vessel type, capacity and availability are considered against the needs of your cargo and route.','Voyage requirement','Vessel proposal'],
 ['BIMCO CPA','PERSONAL DISCUSSION','You receive the proposed BIMCO Charter Party Agreement. We discuss the commercial and operational terms together at the office.','Client receives CPA','Office discussion'],
 ['Freight payment','AGREED TERMS','Freight payment follows the agreed charter terms before vessel positioning. We do not use Letters of Credit (LCs).','Agreed charter terms','Freight payment'],
 ['Vessel positioning','TO THE LOADING PORT','With the agreed payment stage completed, the vessel proceeds towards the loading port.','Vessel instructed','Loading port'],
 ['Loading','SHORE TO SHIP','Vessel, terminal and cargo come together for loading under the agreed arrangements.','Shore storage','Vessel cargo tanks'],
 ['Sea voyage','TOWARDS DESTINATION','The loaded vessel sails towards the discharge port, with arrival planning focused on the receiving terminal.','Loading port','Destination port'],
 ['Discharge & delivery','THE RECEIVING TERMINAL','Cargo is discharged into the receiving terminal, completing the voyage and the agreed delivery arrangements.','Vessel cargo tanks','Receiving terminal']
];
window.NexoraJourney({steps,starts:[0,7.875,12.625,16.875,24.625,30.375,35.125,39.375,43.625],source:'/media/nexora-chartering-continuous.mp4',mobileSource:'/media/nexora-chartering-continuous-mobile.mp4',stageId:'charter-stage',videoId:'charter-operation',label:'chartering'});
})();
