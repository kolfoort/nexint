// Remember this device only after an explicit choice on the login form.
export const portalStorage={
 getItem(key){return (localStorage.getItem('nexora-hours-remember-device')==='yes'?localStorage:sessionStorage).getItem(key)},
 setItem(key,value){(localStorage.getItem('nexora-hours-remember-device')==='yes'?localStorage:sessionStorage).setItem(key,value)},
 removeItem(key){localStorage.removeItem(key);sessionStorage.removeItem(key)}
};
