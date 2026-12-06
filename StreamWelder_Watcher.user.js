// ==UserScript==
// @name         StreamWelder – Video Watcher
// @namespace    streamwelder.m3u8
// @version      1.9.1
// @updateURL    https://raw.githubusercontent.com/zotoldi/StreamWelder/feature/direct-mp4-downloads/StreamWelder_Watcher.user.js
// @downloadURL  https://raw.githubusercontent.com/zotoldi/StreamWelder/feature/direct-mp4-downloads/StreamWelder_Watcher.user.js
// @description  Detects M3U8, direct MP4 and Videa WebM media URLs; draggable Link Grabber with saved position.
// @author       Chatgpt&Zoli
// @homepageURL  https://github.com/zotoldi/StreamWelder
// @match        *://*/*
// @run-at       document-start
// @grant        GM_setClipboard
// @grant        GM_xmlhttpRequest
// @connect      127.0.0.1
// @sandbox      JavaScript
// @license      MIT
// ==/UserScript==

(() => {
  'use strict';
  const FLAG = '__STREAMWELDER_VIDEO_WATCHER_V15__';
  if (window[FLAG]) return;
  window[FLAG] = true;

  const found = new Map();
  let button, chooser, feedback, badge;
  let suppressNextClick = false;
  let lastScan = 0;
  const ICON_DATA = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAABCGlDQ1BJQ0MgUHJvZmlsZQAAeJxjYGA8wQAELAYMDLl5JUVB7k4KEZFRCuwPGBiBEAwSk4sLGHADoKpv1yBqL+viUYcLcKakFicD6Q9ArFIEtBxopAiQLZIOYWuA2EkQtg2IXV5SUAJkB4DYRSFBzkB2CpCtkY7ETkJiJxcUgdT3ANk2uTmlyQh3M/Ck5oUGA2kOIJZhKGYIYnBncAL5H6IkfxEDg8VXBgbmCQixpJkMDNtbGRgkbiHEVBYwMPC3MDBsO48QQ4RJQWJRIliIBYiZ0tIYGD4tZ2DgjWRgEL7AwMAVDQsIHG5TALvNnSEfCNMZchhSgSKeDHkMyQx6QJYRgwGDIYMZAKbWPz9HbOBQAABKhklEQVR42t29Z5ydV5Hu+6/1hh06q6VWzrJkS5YTDtjYltOAbRyAQQZmYIhj8jAwwDBnYGQTTI5DziYZbBiyMcFBzkmOSraVc0utTju+Ya26H969d++WxaRzzr3nnuYn03GHWrUqPPVUlfC/5UNlzZprZMXGFcLq1WzYcIfw/8OPjRvP0+XL0WuuQUVE/49+sWvWrDFr1tzur1692uP/0o9Vq9b4q1ff6IH+L1Oo/+kHuvFG9a666hqFa11L/1W9zfcw/ZFNzDk8OjItqlU7TOh8I8amaSLgYTyDOieqKICNazjxJDCBFd8Tp4nnrHXOqXqIAeMszqg6wQI4I8a36qxaaxHjiRGRKE3VF08lQIxDnSJeoM4mzqhD09SJGER8o1jrVJ0n4mkUWXE2QXEOIDS5VMJiqb9n3v6zV4b7nvvi3FBq49b7Xr16tbd8+XK99tqJ9/3/6gFkghfb/PrR+3TBnXccuGD/0NMXHjq846SR0YOzq7XDPamNSFNLJmdF1WUKZBRVBQeIA1WcCqKAaPZPQV3j/SmNx5CJx5k4cBBB1eGcYgREBKcK6lB1NA2Ia5y4iOKcheb3af5u9joFgzE+vpdzxULfcCHfv62nY9Z9A1OX/uHi81bdfemrZLxx9032//+9g5D/uqlRc+21AuDCsMD1X6xe9vCG296we89jF+4f2to5MrqHam2ENI1RTVNVURDUaUN22hB4Q6jqsjcsAghqs6+br8ypQxqfq0NVVLIjaB5FdqCqVlUtBpMdUPZTca4pUFpKkAlds6fX7PCf5cXUoTgBjIh4vpenkO+jq3MmfV3zdvX3LfnZwrkXfOtz3zx5Q/NG3HTTTfZ/6wE0tV4Efvo9veKeB379Txufufe5O/c+Qal0EJDYGA9jjBExQqZtImTaKGQaLU0RqqICTTukqi3RNU5BVK2KNI+ocSsaGo9o9sjZTRGdECxC85cU1eYzZZ9NfN+h6hp3TlWaKqLaOv7skRSn1lmbOKep8UwQdBan0d+7OB6YsvInS+ddsOaLP1i1HTANDdP/xQcgrF79E++mm66y6+/VJT/+xX2fWvfkb698ett9VCsjaRDk1RjPqLOizmVCFNMQYUvZMaq4TOMbP2GyGUERaYhLHWCEljAbQnLgMguTWZ2G2QEEaVmUhiRddnguU4Ts/FzrV7IDQEUck/6s8Vpc08w1HVXz6BS1NrJOU7+zOMOb1nPs8NT+4z90+70f/pyqZQ1rzLX/SZP0Hx6AqopkKuu+8a9jr7734Zs+/dDjv+4fGtqR5MIOATHOWRqGRl1mD1QQQUzjxbvWU2UaLXLkrZfMxjTsg0NVpCHTxoEhqq6h/KZ1SRTFZSfQeJkt8aKuXdjNv8gUoOVbQFQaKq+g2WFkaqC27UBaEmkpC4haGzvQsK97MVN7jvv1tN6TXn/L3e84tJrV3k38xyZJ/hPCx/d8/fia9Z+87f4fvfvRDTdjkNgzoe9c2nhBkqlXy5g2BWQbZsRp87EyEzNhIISG420Y5uz6O20eQFPrQJrn0BJE8y0ojuzmtYxLy7fQND/afAgFLNp4JtGmZ3JN8TZMZ8M0qU74/iMOIHsOAUTTtOaK+f6wv/u4Tf0dy1909xMfe/o/cwjevy/8a0T1Dkztiut/u/arb3584y1xLiiAqudsmv2Sqog0lUQle1vaMA9N7VOZ0CJVUcSIwTQ0vGGHGwenKngCBoOHEQ9RDzCImoYUDaKSHR4Tn2cOuHkoAAbNnr/twJq+pmUDpfGgouombqZM/n1pd/0tRWgoEipGfBPbalKrH55hNXnJ8vlX/uaWwW8NZVHSWv2vHoDccQfe7t0ftia6/Nu/W/uV1zyz7c56IdfpO5tKI7TTxpWXtkim8eraE5WGC81sRENEghFPaAlfAU9EBSO+eBpkQkYw6uFLjpx0UZQpFGQKeaaQNz3kpZeC9OJTxCMHzoCKog4c4uHRfEZ0slAbR9RSDNWJ+Cg7jLZbps130rJ80rwTkgW02SFhjHVREifDfTa1lxwz/+U37j344UrmnDnqIfhHDzVv96699vz04/+8+cO/vesrr31m291RMdcVpknc0FND07Q0H3iyDRfQ5pXOBCIte97U+uaby8yVwcPDxyk46yiYLjq9aeTpJac9WvA76A17JUdRPfXxpUMyMVpim5DidCwdljG7T0bTXZT0AFU3QkI10zQJEPVwpK336VSZbN/bX5o0Xrxrj1kRc6Rbzn7bmEakp76f2igarW1dgno/XoNeuJGr5CZukqMdwrN8wOrVN3o33XSV/e4Xkkt+estHb75v3Q/iYq7HszaVCZ1uXkMyh5pZ1MbLEkTANK6qNrRk8lNK64l9DTFisE5x1mNqOJs5wQrtNNOkr9DDrMIUpvr92udNIWf7sHGBWAOpJBBZh8En1oiaLZOKRYyPVUclLTHidjNoN7M7vp/96WPUdQSDr74JcWrFqZuUZ7TdyIZRbXgJHM+K2BqOTMlCrCwfoaViTuO0mBvI9eaXfuCpPb/68J/zB0eGgnLNNdfIOy6/putdn/7uE7+/6wtzjZCqy0xVyxbqZLGqOtXGPZt4CU132zRDDcE3ftOoT8F0kdg6cWqYnVvMWVMvZI53LIWCz/yZeRaE0wniLkaGDeUqOlSPKcWp1FQYjerUiYi1zGDyDBtrv2ZMd5AzXXT5M+hiNjmvSJc/mzzTSCRib/IA2+I/Meq2NfxLgFUL4lSQhjlyE36iEQoczXo0fV0zrJ2IqhqpBqJKqt35BWl/btkZT+750XpYI0dmzJNM0FVX3WRuuulaGw1f8oFHN9w8L02qUeB3BKq2FQpmyaFkprYR7dE4GKGZyjTeRivtbxpVA3jik2MgXMB4tUSvP4OXHHMl588+l8AVyHWmzOrqxq8YDg3DnoOWUmR1NLGCDUFD1FpCUio6xo74EQ7aJ0n9Ms6ljLjtHEw2gICf5qFm8MTXDjNDZgWncHL+DYyyle3123XMbkPFQ1QagtRW2DnhG7SVqbeiiuxzzeCSCefcTDbbI+daMlgo+z2fAC45msWRIyAG/c0PdN7Xvv+Rjfc9+v1cGORVVQ3t/qlhUWmhAtoIRBsRjLQcGq2DURHBw2DUIyfGeXi2hwvnXsibTn0ZM/PTGR+v0lXw6JQcz+wvcc+uTTw5vpnRal2rbhyLMjO3SA6nWxlxe6kyqjVbwkra0EYhdRExVTApiUtItZopB4ZEKyQaUZA+ZobPkT5vCWW7l93JfUSUNHPWrk3ok/S98TNp+45rJNYT4bBT14q/mgZANXFdubl+b+HY8zbtufFOWO3RZor8Cez7JgHcbXfd+fZtux8oCkTOWX/CJcmkWBhpao00zKFOYDBNTcGI0SySAY9AQnFWmOov5jXLX8tVK89WL0TGKhWm93VweDTm+s2/49c7f6f7420gCYollSpWEx6MK6qStgSQZdsTTrIVyjoA08h700Zm7hNKQEqd7dGtupM7pc8sYpq3gmH7DDUdaqbWRyQaE1FSplxHmhrEqWoGALa+PRGjqrh6Miw1M/Qe4E5Yrke5AZmzufdGnfLx735i073rvjPNF8+6DDTMfpqdrRgatsd4glptc6zSFuc3XoEnRgNUnXZ4U0XTHMsKJ/OGpVezdMpM/KCmvf2BhAWfWzdu5HuP/ZzHS/coYQXPKFZTUo1xmuLUkj2wZChmw9g5tTQBG22P9Rv/m5y0NRC6Ru6QZdzgSyipRrgM3NXJ8AhMdsLPipwmIAu0CeJOKKGoOpzpzi2IBjpPW/74zq/tyHKDzBf4AGtW3eFdu5b0T/duuWjv4KYBm0ax7xe9pqZLw8tLhuZMxHBNhysTOiJZ7UiztCjEWWVauFDybjpnTjuTly94KTYKGRmq6pIFRSnFFT5/77f15q23kAaHyXX4WBVsajO99QJ1KiRO0OZBNLUyy4FbWMEkG82zbXjLvmeZMIHm6PAGqLthUiI8zanDThJ4+2MeKfwJQcuzEj1pfVcE1SSxpUItOnQJ8BW4o2XvfICNA19WgJ0H1l12+PAW9UyAdYpkoAAt8LL5wqQNMW44p2ZwKQ399whwznBc1+nYWheXL3oeL5p5MXsOptTjms6dWuTxwT188snPsHHsEbo6PHwTSq3kNPR6mNYzBWNER8rDlOrDhPkUNSmRreMyuz8RrrtmEiiKuDaz4Y6SzU5IL6aKc4PM9E6mziiDyRMEksfJs27OJKPRulntIN2k/7ayOMmkYSS1FaJk9MrsANa2o38NQHiXFi577XUbHnziewuNeImqmmb0KEdJH6QJ3jbelGmIPUuvA0QDOaHvLDriuVy04GQun3MO23bHWAd5E+rmaCOf2fZRDqc76CwUSBNDB/3ywsuez/MvP515fQNIFQb3jXDrXQ/yk1t/rQcruwlDS+zqpC5GcVgszroj4ANtt9ETglIwxmQ+QZuisnj4Mj88H+usbo//RGiKpBrh1DYzzCNgDD3K4UwAttKAVhoRYJZTiPX7wqVDxxWvWvaHPf8w3FRjb82aa8zatddqX/7dyx/ecNN7Dw4/pb4JxeFaz90MwUTaHLG03iceguAJmmm+4DEQLKJPF8orVp7H86c9lx37IwI/x1BNebK0QT67658Zd/so5vIkiWFe73L59Fffy6vefQHzpk+jy+bplDxzOqdy9tKVes6yM2W8kvL0vp0oltDzMwFNWMIJAI7Jmt5EihQldZYkjYnSiCitktqUelrlQLRB+lkpfXKMjLvdkvc6SbXWAvAaeebEmz9CKxuJGy0MYyJNEgFxzrrQ7+rEK/x6sLxudxYNbVSfOzJ7tPfQEytq8aiHaqTq/Cyx0wlBS9O2yWR8JHO2qBXy0oUI+JIjqnr89aoLuHjOc9iypU53mOfGnXfrltIBebz+Yy3pPnJeAeuQmR2L+OL33sOy586ifiDCHRK0orgxsKVE7ZgyN5ytH33hu7lg8bl8+a5vsWHfIxJ4OfXEI7YxVtNJ2tgUeGwj4rQO4igGeaZ1Tqen2EMh6KavOF2spoozktqIWrKf6fXnE4z5PF29VcTz1QSOVF3LfLWHnRnI6prybqJL2ZdZoYFW+UHEplr3Ux1fDNyzioOytj0MHR4fWlCtjbYSinYNauW0TThXpZF4ZZhlah3z88fR4w+wvfokSS3H25/7Ci5beBr790XkO0O+9OgPuW30j6LeiI7qXnwJRTxRLRf1XWteK8ueO4vqrjqm5CORI+f5eB0eaYxU01THR+rYGpzTfzrHP/94frLpp/zoyR/I4coBDb0cokLqQNVisaSuSiAhc3rmsaz/JBb3niJ9HbOIkxqe9BDHHpuHb2NG/jQZrK4npcbC3oU4W+L4BS/iTLeC23bcyFMH1tOV78I1HHcb82byBZgMJzUKUNk9aQUELgbn5kzKhO/gDgCiqDQ9SaqTYVeOYuZap2IBXxS0QCenTlulDw6upV6Dlyy9lKufe7GMHIg13+Vzzd1f5J6h28QLq5R1JLuUxmlSF85YeSqXXnYq0eYEE3kQK6Hvs+2JElseGyE0sGzWAF1hkeGxmKFaFYlC/nrB3+ip/WfLdzZ8Tdbu+j3OCaHkibRGwXTrvO6VsqzvDBb0nMR4/TAPbPslF816j35z4yvl2L4XML14LL/f8R3OndnLptE7iG2JWcVT2Tz6axZ2ncasnjm8dOWbZePsu/nVozdqR1gkVXuE6dEJ098AaWhHs2Ui8EVFnaY4SfuPCkWk1LtTGx1h69r8equm0biO2kTyLdPy89l4+HEOVPeyrO9U3nvu30hpPKa7O5QPrb2e2/fdrD2FAiPpcIYvChgJSGOfC1adTpAYyodjPOsRhB6//OYOfv29LVqNx4lMjd4Bnxc87zg5c9HxWtAio1Gd0Shmqluk/3Dsxzm970L54ZYvs2NsA93BTPrCefT6y7hn78/ZMbKTLm8aVVuhZsc4e+6ridO6ltN9XLH4o1JLKjq360RGox1YU2ZuzwkCOV134E88vPsO+ZcrPomTWH710L9pZ6ETq9oW4k6UByRLQUUmim/N8LjlC5wqBukCWMuANg7gjmbIZpqAUqMeyxFxfjPSB9e0dw5fAkbjQUZ0LwV6ecMJL5eoLPR0h/xiw8P8/KmbKeaNjNp9aklafkQ1IPByLJ41SxgCNy7k8x73/mo/N359vfrdNSQfYYg4MFqTL/1iB7+f/6C8+JTzWNq5VOsly2hUJUmEU8Ln6/zjzpDfHbyeW/fcyM7Sg1JPK2qML56E6iQhZwr8dMd7pJaWtGoPY9TjrOl/p4phuL6d7aU7CLwinuTUlxw9uRkkfqrfuvNL8vZL/pZbn/xjRijIcLCJwr1Ko0SqEyUHaYCRz0a6ARMe9QZYZxs8mqaXb8sotd0TP9syJVoCW+CMqWfi6lMwoeO2jZv58gM3aiHvc9AewhE37KjD4KEuU42CzakbQuywkuTQ236zjTgcITUJdVsnoY71I/WDiCd2b+TxA+s5e/FJXDz3Mnq8AQ7XYw5EFbAdenHv37G0cD63HPiKPDWyjg6vn6FoB3sq9xO5cXwTNjAfIfS7iW2UeUcX43t5NfhYjUldFVVHVzCTsWgEv2CY2jldBsf2qvGkrQKibUBCg8rSCm/lKMIS5IgSjD9hs1RbsbOZfHoZa2CiPC5tz++ZHIF2MbuwlI5orhSKEeqM/usDN+LCEuPpXpym4sTitOneVRSLGqdUhGQQdRVhPEo5NDZO5FVxrk5MlZSYROukWkfyCY46Nz/9W+7dezcXz7+S03ovJaSDEVulXo/oMSu5asaX9dHOn7P24Dd0f3U9vingiY8jyWA1TTKAzsUodRKt6YSxNYgEGBMQpTU6iwVdPGOB5GwPyL5GSCvSnmm3W38niGnWm5E/VwhrfZgJPMOaZhx9JNbRDs9Km1cXRJw6ApMXtb7EjOp5xyzj9iefourGGHcHqOoYKlabmatqxlawLlUlIa044mGIRpD6mKPmytQoS50SERUiykSUSaVKIhUSqhRywnh8kOs3f4HPbnonm8sPk/OK4AoMR2WGxussNi/mZbO/y8lTX4ylTmzroEGDxJXd9Jobp25rGruyqFqaMIQAvucxXipx9rmnsSh/HB2mU42G2QFhMHpkOWWi5tcCJ0Qmfqd1cSYnEBMH4DgKT+eIEKipvzRBDg91KalWdbB8gPOXr5SgHOhU209qyoyku1G1OJdi1aFqG4wzxTonlhQbQW0UaqNofRwiWyLSUSJKRJSJKZOaGs5PUGMxgeDEYQSKQY6tY0/wtaffxc/2Xic1c4ic6SRVGI7GiGt9nN55DZfP+i6zuk6WxFXEEEqnP1M6wumU0/1U0yGK/jSm51fSE84jb3rxJSCuJUybM0Veefar5Jd33cL0WX34aa8E5BsCMM3b0MqOtWHepJkUuAwvdgrOacMAmaPfAGmU1o4u/Hb6SLt7MPiSk9imzOiermdPe45Wq7Df7ZHdyXqUBKsplkz4TYPp1IlTh0pKWlEqo1AbF+olqLoyEWVNqBBLmUTqqJdgceTDIjYyiAnwQx+HI/RzeMbnvkM/1W9s+xseG79BjO+BdEnVlhmqH5YuPUMumno9Z838ADm/g7odpRIf5EDlIWrpQRmPdxNrmU5/gI6gXwoygxiVT733Q3StP4ZH9z7K1GKfePj0mSUIHkZ8DAYRM4FWNCv7KrhJFRRp+2cm34ByuSxNEl7mcHVCvm1g1hGmTESNCKgvOXVJnnNmn0133MUD+7bLD7fciPFiSZ3DNQsXDdi2jZ6CJSKqQHkEKiWlNCJErkZsSpJQFktN8GKJooSzzj6RG/50rbzrA6+UKZ0zcFGBQr6A7xtUnBS9LsrJCL878GH9xf7Xy1D6EDmvB9FAK+khqrVYF3mv04umf1/ndV1AzR4WEZ+aG1VFsM5KzDij1b2U0pJ8bs2H6d46hx/edwNvPvn1zO6cT8UNM9UcJ50yvWFuTIPJ4bVJWcSpcDQVbtTN/aPeAHXasvWNf9L8XCaKLNJuzkLtZI53EjPCxZzSd5KMjMKNW36u+9LNGWLZAIusukncnMRFJDbCk1DiiqE0AqVxoVwRYleRhBqJ1jXVOiqJ2tRxwinLZMmKmbzhPZdw/c3/JJe+8EIx0RQ8LVAIc6govvHJ+13srq7TX+97g94/+iFxXkkC+jR2EePRXoinc1r3Z3lO//tItCaV5BCxK6szFT04vItidz9f+8ineHn4Yn50y02sq9zGosKATs1P1diUsGqZ562SgI7GDZAJvKnxhtshM203IZmTn3wDOjs7NbsBaUPjXTvLMiNVOSuTOTWZ/ZseLJYVnc+RRR3HyuJwmd5zeBMPDd+DmrqmLsGRNmANVSOG2CbUXYUp4RzmFc4gL93UY0upCqUqlGuOROskVEipY6mrI8EYIa5lWE+tFrFo+Qw+/aM38PGvvkWWLjwRV+3UQlDE931UHaHkETyeHL2e3x94FXviX4tHXtAcsY7JWP0QC/NXc0Lv34FJxROPwZH9zF85lRs++iX6tizgH7/3ZS4+6RJevvR17DmcMrNrFoEXaFn3Mjc4i2necjHqq8FrxDtGacAzGUhsGj6hvYgoGCPuqDcA7AQHf0JdW5atzf+KKBgN1Nc8J/cczwtnXElchz8e+g11UyKmIln1wDUwI8N4NMK04jQumP56lnVcwuH6Tmp2iHrdY6QKYxVhrGaItU6qVU01auQNSVYRa4BaRoW4mhLXUi6+6jlcf/M/yhvf8grpkJlInCcf5rLESJCc16Pl5IDed/if9JHSP5Gaw+JRxBNDPR5iadfr6dYTKMWj8ubX/638+u23yzHrT+GLt36BG7d9mdP7T+TRoQd4dN8WmZVbIB25LhmzewhNB/ODs8mZnkbY2vQD0iY0beO8TsBFzQaQZ0MRSdooYLfHtg7FiBijMnEKihqxzqrvG13RvZy4GrBrrCR7qltUtY7VRBHFE49KVBXjOb382FfKfH8Vt22/kbIbwRKrL0I1EuIa1NXhcJI4q1YiRH1UwKI4DbA2uwG2Bl6DBF4tx3QW8rz7Ey/lwstPkU9/8Afcedda/HxmOlOX4JkQnzy7a7dqyW6TM3s/Ty6YjXMpSamDVae8hudf8VrO817Mhz7zCV5w3OVcdtxlXH7i5Xxtw9f41iOf4oQzz6Xbm6c9uW5G6+NiKTM/OIvt8R1Sc8MN5LVZkJcJQkJbwaqZ0CrG/DkfYCaKGE3uvDZS6hYwLU38I1XLQH4qSJ5D1YRyvU4lHcUYzYItMYyWx5k9MMB7V31apiSn8uDOdQzF2+gwvVm5UhPqqWO07hiPE0pJQqI1rEZYYqxrZM+S4mwKEdiqYmvZQRAbonFLaU/Eyacs4ls3/g/ef+3b6SlOUQ8fTzzJLqyl6PVTsXt1Z/Ij8mkPPV0FrnyD5cOvXM25+17Kj371G7654X+wrbqel654gT6+dx2fv/8jdOS72DW+RTu1SH9hGlZTjd0Is71jmeUdj4IavIwg0DBAJoMnGnBZBuU04WxjvKPnARgzYWUmohVpFtknHDIiGbon04KZYi2UXYJ4DksinuQRUQ6PHebCM8+Vfzn/B2x/yudnWz9CMeygP1zGwfgpSuleHDH1RKmlMbW0TiWJSDTKYAuNURJUkyycTVJcBdIqpFXF1pSk5kjriiaGw/uqGOtz9T++iGOOWShp4vA9H98YfBNIGPh4aQeHqzs45YIqr39TwLxKjWs/dx13P7ORRdOXsPqkt7Jq8Spe96s3yZfu/RjdYReosqe6Swogc3vniHVO6q5MR9ChCztOUKN+k6qJiMG0zJBOuE2hRQ9Vp95RTZBLU2krLDQqCV6DbKgTtdA26m1vMMDu0mGpJAk5kxBRRbEyVBrU161+nZye+yuu++lHWNr3PM6a8TrKUU331O/Hag0hRFGiKKVqq5JoFSeQaixOLdYYNUhWhNeENEkyza/rBKXYCNZZPE/om1pk955DfOot32bDkxspFnOkNiUIAlyqWi+rHLtyJX//yjdyit/Jobvhyw9/mes3/zNzZ8zn5XP/Wk8594uyr7yXW7f8np5Cf/bYYjhY38OW6gh+oYCHj+cLxRBmyHzJSZcmlDANzpq2gRquDTFoBTDmz2TCahV12vqjVk2/kd1p0x41LonTlJzXyZbqBsaiEUpRSip1Dpb2cvUrXytndP4Vv7jlPqb05unJzcTYLq3bUTx8DD6KRYCaS6WcVqi7KvV0HKt1dZKoYlGsKE6UlNQmaB1cDC4CGylxJSUf5CkUc/zkR3/klavfo7+9+beIn+KJIefnSMrQ2zeDf3jnG7npH7/KlM1z+O4Pf461MGvqbK48/u2cN/sSStVURisxnf4UFvYuJkpjFRFNnaPo56mnEYkXoVjNeQX6fKTX9VA0fbT4f41bgDQKVs3GtwkK3ZE0U3zWNlspoibBdELQjZC/0eojzX4HRVGx1Osiw9FOitajJ53K6PioXvrC8+Xi6e/lbZ/5a85efBVaO4bd1ccommmS4T+KJUXw8CSgnkREaVmtN5axHEmziKwZUmBRjNg0UZciWCFrSxX6pxZ4evsuPv/5b3Lb7feoFzqK3T5OUVsRCfwiV/7VhbzpylfI4uFZ+tufPymv+tlV9HV1ce7Cy3nhvKuY0TWNH6z/Mn+78n+QupRuKTCzcx5PHVqPOqUYFjln8UWEQUqQGhKXghP6Qhg3BfyhAhP1QXkW7VClnZ4kWQPIpANYBazNWkSa5qeF5bUzAtRosyTpcOKLx1PljVq3JRmQIpVKrHPnT+evzruaL3zs66xa8iq2j9/Dg8M3cXLPK8hJH0okYCiYXkU9UCtWI2p2RKxUGkbOAorBZvZQfFQjVCNcCmls6ekr4rD84Ec/55vf/AGDwwe1oysQjCGpKxoZOfN5p/H3b30tJ/cdy447BjlUQWrE4DuuWn41UTrOtzZ9Vm/c/BWZ0T2Xly/9ewINiA3M7VoG3CxjyQjXnPFVBg+P8ofgF+w+uBfj+dJhYKAbDgwHBHSIES9rhcWKE23wZUExmtH0tBkQYZjshFs3wLlWzVMnGnvMZARUHYiHqkUQ3Rk9QZSWKHbOojpe5sqXvZCnH6hSdUPsq1T00dFfE3p5IlfCaoIi9IcLpZTsl1RjVB2JqxNpBXV1zZyZxYgFUkREDamgFs93FItgtMimrU/xhS98hQcfepCgENDbHYoqVEcj5s6bz9++/W940aq/YPeje3jhe/+KXJDXr730G6wcOJ5/e/kfZevQFv7utst0R2kTnWGvVpNx9oztYnZhuYyVYcBfSuzGuPq0DzOHk5kxpcR27042HdhIPijQEeQpBDA1LJI3RdS1USA0q4u5iVC0QcLLGEIik6/JRBTkRNphZ5rsMn02B6aRMMhBu4kx3a+1tErdOyhLFyyTRzY8wpT8fH1k+AZyXgFVRyUdxBJRSw+JdXUSLTe6ZXyStIaVcbU6gnVjGEnFCHhG8Y1DSMnlnK575D7uffAhvvv97/DWN7+FdevuoavLIxcKLqpTSIXXvv5l/OzH3+Slz3kB/jbD/feu4/ebb8b3kWLRk8PRTvnmuk/w979/uQ5WdtCX68eIUInHZcf4NolTGKs6esP5vO3UL7MsXMUHHvobFvUt4U8bbyG1iRZMgb2VQWomxivEWBdP9Ns6eTZNS9uYDDy7JbllgsRrgzlVs3TXtVyHNHtmM665AXUauxKBFEldQtUdUgmddPoDbK8/iCcBqYvxJJCecDbj0Q4OxRuZEi4gMAWq6SF87QGNVHUckRhPPDyx6kuTTKViJMUPDdt3bOZNb3494oR8PqSr00dEiUtlli2Zz9vf8y7OXHkmN37jJ9zz6AN8/I2f4HlLzuT613+d05eezufv+BTfvPfbDFcP05frEaeOxKUN+rDq9tGn5ISuy6gkdWaExzEQHsPjQ2u5ZPEL+c3QN3hk7/1MLcyRwHZpmYN4IbJhcDMR5awhY6IG1urfYKIJS1yra824o5ognEhbg3pbWUHa+quarUeSlS1USagJJmW8WmL7zqdYsnIFf3hir4S9ebWJk5VdL2Swtpm86aU/XMhQ9JTGlFsNemhdPInwxWkOhydZx+OMLpWCpxwqWzwPfN8Qek5D4+EbFaMpUqtxxUsu4+/e8c/khws89Yv1fOrrH6DY08v4WImBKdMohj5Xf/U1bNr3NJ2FTp3Z2SuVJFHrnPhGMBLi1LJ1/GGtp4hzPjdsfy97xrfzmdN/yXpNuObOt2tn0ItHKKH00F/oIx332FHaoalELeRAjlKybXUvNknu5kgnPCHuRoNso+lQW32jOEG9tqNxuCytEEOiNY3suBQLofz057/mBx98EXc9Mo87Nz8pK6atIrWZWYt0mAP1x7GSiE+gYDEoPo6CCIFJCcSTvGeoOJjX66jF6FjNkPcdgUBglLwHoToKRnjNB/6BS577Uh798R0cu/i5zB2Yxdtf9DZOOf4cnt65ju/f+mVu2/ggYVhgRncPsYtFVbU3Bz35kO0jCcgwi6cuk7+Y97cM14YIgzwbR+/lopmvZmP9bj708NswBGKMqC++xlplWediMYHTp0qbidw4Jmsjyrp1ZaIHTrOGUJV2qq7+GSiCrCm51RXVOrZWl1S7L9CMp9Lg6I8ku8iFOd2+b5c+ddduPnTp+3j1qe+iGo2zp7oOFHbX7kdF8cRHRMVI1ozaERg6PKHoedLt+3R4IR052DIoemBM6Mk5ukjokYQZeRgwMYs7nL7vug9yyXEX6w3/8ja+8t2r2bXrYYodU7j4uZfwqzu/x89vfSudZiP9HT3kAoO4OqHJ8hpPjAxXxgnyyvkLXyXvWvkztg5t4mtPvYpazfKe43/M7N7pfPDhV6BWCLxARb1GG5Jw1pyTdFD3sKP6FHgp2jaKhEk45iRYWp/V/zrpBjRKkqITHV2uQU+RSbQKB4g6aVA01DHGLi3IAKoptz19J3/Ys5XTp72EOcecyZOH7+ae4e+S87pJbDUrPBgjnngkriKBlOjzCxjf0e2FLNJ5jNWfoSefY24xkfGqcsKCULs9jwMHImZ0e1y15hpZlF9C7ZFNaHKI8045g2lTe7j1rs/xo1u/xf6xUR3o7ZZDFauhSVnYL6Q2kG2HLSqRVG3K8hln8xez3kKnO5lKSfn17utY2PMc+jo6WHvwm/x460cJyBN4Iajim1BSazimcLyeMH2h/NvTd6uPj6MB4+sED6KJabY8WWNqS6OQKX+GFWEnkLisE7gRP6moSKv9dGLYRuYHDIa6G5OaHFJrhZHSAT1l4Gx5cOdmHq38gFn543lu99vYV3+Ucbub8XSXRHYEkUQiO86YbmV54SzqrkqHH3FW/gTE38nWaAc9vtEFU5BeHMdO8SQ/VGP1Bz9JV2mUTbd8hmXPuUJe9JevJnYpf7r1E7r2sXsQv5NZ3R3UkkhXzjJs3G+xkcFqSujVWdC/hFXzXs408xy++ugnKeSm8dIFn+CNx35dp3bM4JvPvFLuO/Ar7QqnYRrgoyc+HoHmmcZrj32FeArVxIrxY00zlLbV7t9G2WrBBhm5OSOziSfp0W+AmhZroUX5kkkNZ21haWMeT4OYqmIZd3sp+J1s2r9BXn78pzmcP0BarfNU5U7t82bLlvpv6QqmkvM6cFrNnI3kWV+7m1WzT6c+bsjnIop+wpXF09kSBTKU7NM+U9N+NdJXHeHyt72amQOOdV/9uJZqypJzTpT6yBh/vPEG3TM8Sn9XNyZwRDZhpO7IizIttOyuxhwz0MvzF11Kh5xKhz2Ge/bfxr3DP+cl899JKFZjHeZfn/wHDlb3aXc4kHXPiODhEUiATXOyauqlnNa9EhujkR2hausUvW5GbaURprS1L7X3J7T8sII7wgk3g6DUpW3N0xN9YFn3pmuYJmkbcqKNMo4Th8URS2AC9pV388zIesarwhSzmCSo4SQi53VRsYeATo11GKOWgh/KYGWX3l/7lfzN3CsYH9+BCcbx/Tozu+YQWV/6l1YJxgeZetyJ2nfluVL/xkcY6Exk8WWnUx6+n82/uZseA1FnB50S8ZxVs7n11r0Sg+49mNJbgMW9s1g65Tn68MHDcte+j3HlwqtZ2LWQ96z4LF35OXz16VfKYyNrNTSddIV9pJogeAieGnycg6X503h+70sZL6Ua5Bx3D95NbziFofRQ015P0vujk2oFRLw/Y4Kcd5Re2EkGjdYsH5nonVIhoaZWIhAn5bjEM+PrUZaxrXa7ltxOil4POckTmKIidQnJIxKpwdIT5uWBwduY2ZXwsvmn4scpsdYgP4xvYu3ORXQsqou/+iXiDv0Wv+ugzlo9X0xunNHbn2LhMTkOHlbyVUe15rH78QNMLfqIqswPQ+0K+7C2SLm6n22j67WYc9IR1HBuTPdXn5Dvb/0YNRfRG/STqMNq2pxAgeCJIFpgClf2/y1p1Eln6HP/4Dq2V7bj/HHqWmlr2dMJOFSf1aWjItpiFK0GbprUJyzNnEvbkohGI1sTVWpr0G4fvuFIibSEJ6E6TWXb2HrmyTzypodRjai4A2rEEhoPXzz1PSH0jATiCD3VTq8o9+9eSyjb9IXHL5MZXUJoqnjBYUxxP95Zp8PSY9HNP0EuWYjmQ5LNm+i6ENINw+Q8R1/JZ9t2oSiGnlDorht8Z9k7XKXiQub2dXJOfzd1N5X1h9Zy/+ATcigZw/d6NC85Uk2yYR8iWZCtBl98Yms5p//FMj13HM6WcT7yp70PEHroITsoTiyqdqI7TziiXV0mdVqqeVYUlLF0cUh781tL/A1WhPw7020EIdEKoPgEuqf+mMwpnKPWWXzxMZLNE/KNw3MpniqeOvIGOkWZFsDCTo+gvFWe3riN4rIeZp41HX/FieIvuAI37YXgHYtZ+SUgFDgAS6pg9xCespvicCxTDifMrnkkZUs0FhFHMFZJZUkl1VotoR57FEoxmw8c0mRoRE7sWU65bhmtx1QTS6k2zlC1gqrBEw+RQJxanRUcyxldL9d940OcN3uAW/feJc9UN1PigGRsqrRtuEfbfK7JPSytKFSOhKObnRpMjEdqzc1zjWE6E1O4jtY70GrWB60QennZF23gafkjHX4vo1Yljev6nte8SOYeexrFrk6KhU5CP6TgeQQGKQbQEQg5SSiEKUFBCacbSmNjDN1zmFlLtxKP3UZaU2rjEbbuUa8YhqtKKQ6oJh5VW6RSTynVYip1Qy2y1GKPahUpV2PqcZVarU5SN2rjHqxzqFXitCiLukJcocatZadT8gHjsYdogFXDJb1vk3LFp78Q6DP1rfKd3d/WEd1GXUtipdG12RpMknXpTghc26yFSotS1zA/DSec3YBWo9tEk3drxMwEMNFAlo5INlqZRjbtUA0im+o/p8ebLaEJKVGVHZvWUThQ53e7oLenAwnymFyefKEIvkeSxgS+jzqLS2MCmzK07ymKdoRTZi9j56Z7MFiSJFJ1MJo6GbdCJRUqqRKpIcWjnqaagDgMqtnIKKs2a53yhIzdbHDWI/SKTAkLrJib8rOnDhOIL4lT9fCl7uqc3/Vmme+dxUh0iAPekPxm19d1n3sUIxaHVaeJtLrrj+DCtTlknZhfJK1E7Nk+oBlStqBoaaVgbS5CJ35XJt0u08i4G3+qiGVMdxBqQGcu4N/W7dR/vMiXk8JufrO+ghca6mmKQ9SqxRiTZceehyNVTzwZLx9iYOZMKkM1HYzz5PIFvELWgB5bp4kqSWqxiqRZSQ8viQXrstJfa4iXirUCqaEoIjN7hKWzApbOVE6cG/PHjaO6ZwwKoZF6EpC4mi7JXSAnhC+hlI6zKblF1439FvEyqDzVBKcJKrYJ14jK5PkSLY7Vn213bfmAgw1362mTAOQZ71kcURHRyQ3JEyGrkWxezsRZK0azmSgqScbHNx5fvHObvv8vFvL23m65YWON8cDHGJXYOpwIiFGMwSPA9wJc2WoUVWU8rlOygtNAbOLUOSsiRutplFXHAGsTbJpkreIoRlWsVcAjFMMJ04RzVhhWLFY6ulOGyzWe2ZPwxXvrrNuqdOQ8rPqqIDP9kzi18DfUNWJH9Ce9rfwV5uZXSE3HiNIaYgSH1QlSbqtrGW0bj9ka8NFGFPLNZGac30CjUdc+rKutG/LoTWKTJ09Jw/40egsMiMkmIOKJqGfAE8RZ9IO3bOHvL5jHtRf18IuHStx3MMGGHp44RTyEgMha6jGa2ph6XKMS1XCeIXKpxmmCumxal00TrE2yIRmq4nmehp6fDW5NYX6fcMLUOi850TFjicf9e6v88tGarnsm4cCQo54YpnX7TC36DFYMDpGpZhmnFV5DYDvZmtyld1a+LJ6HDrvdWrKDjZzXTphhdRxl/qBKY5DsEYMsWr3Uz0rEnKbeRGdTa0pnWzJ8RKd5CzdqOyzR1pQKI4gRIWcgrifi5w35QLDW51N/2KnPP6lPrn7+dF582OOeDWUeOZByIFGJvBAViKxTXB2bFDWNIxKbYG2awb7GI0lqrdvmG6P5sEAogtiUvjCQ0+fHzPeGeeFS2OjQ930t4qldKSLKlE7DtB6fUiTkQkNiPZyq9MsyVoYvpUOnsMc+zP21b2MlAhwjyV5Qg/GsOm2Za9EjJsloq9HFHW0aF86p+XdGlul/YaZlo2jTdihGMhffLFE7VQaKKq+4YBq/WzeuO8oJU4o+ZV/442OjPLytzEuf18+lLyjwEutk/64qG3dXeXx3wj7xxMurpqRoWsGowzqLQfA8v8HVMBL4HoHx6AwC9bH05gJOH4jZf2i3+lON/OJQTj+/tk5oYKDXkKTKypkhe0YtYzVhtA6pVWZ5J+osOUucg63pvWxOb8aaCEiJbCwze3ydUjSs3xfj+61hBKoTw2HaSG1HdFJOkqseHQ0VRJ8t8qO1q+qkuYRNvy5Zzb7FLQIl8ISD47HGYY+87qJO+djPt2k59lBFejpCtbHje78blF/e7XHCsk7OPKaDUy/p4eVdZXbcXeb6J3Nyy75RDQtdEAbU4hQRg+cZAj8QTwQPp0U/IBBHqEbOHjA8sncr/cC0eR188LZx+nMe4gnWKYnLSMDTij57S47QFOiWZZJ3A5TdPoZki+5MH5aUKpYEh1MRpRKl1BIwZgJx1kkoAZNhnNZgJzcJjjaeOfoBGNMYytw+g2ASyVqefVNaTZnaClgbmF+DQadIGPKlXz2t0zs9nBegNsNZVR2+p3R2BRiUJ58Y08cfHwOBq185Q148N0/X4zWd09vDSFJioLOfw9YTK0Y7c3mMUzUGCcTPMmpUl3YVtRTt48BYzBvO6eH2/XU1idBZFBKn5HIiU/oCCka0bKFoihTMTBJbZoRnqGN11O5reEEH6gRVNSKUosyseCYbzNRkPusk8bsjBqdMAuOalQA5qhPO2A5/Tvel2cAtbXWaFltCWj05ExP9nCramCToF3IMW4dPNtm8KxRsqhjPIxBV3widYYDvQRo7bv7DMKtWzyLMGekyRQ0JmJELxSUpJsiBKL4HoWfwgK4gh29TZnVYGS7XmJPztW+qEA0bphd8wgAiK/Tmja6ck+cP6ytUbEhnYCjbA8T4RFiqWhFPPKzTBhDtWsOKjTTHmraaLWTSvJQGpUrl2VhaW/8Amh5hgpqJmODMBLnatEZEtTteaQM8mqGWaX2V/cyAWKfM7vSIraOcCMY1IiNPNEksJy7uZG53KLc8cViLOYMvkPMMgYFStcoZZ8whTYrQ2c1UM4WeqYukt76bPrNbC34IopL3DYGIFgJDpy/YVHjOPJ/dIyGH9hjxwpATFzs99NQIxZ4C9URJrePhp8t05jwGcjBYraDWRyXCYvERLBYao4xl0gBakeZoIteCdqTV+TJhPI6MidoSYwFjPHPUPMBa61rV/Cbyo5NxoWYv+AQqyhFzygXXqHqORtp0zGJVWT6Q42ApoYrH+t1VDhbr2p3zCDyl2/fIuTr9Hpzy0hPltOWz2LrOZ8rMPpbNWSL1nMfuxx9iatcIvgc9HYGKL+L7Ip5BA18lHxgGC8LC45bwmukWV0648Ly8dNpduvm+HYzluylbwRjBTy1nHtvDrRvKDNUTVCGQRveagmlANqYJP4o0xsNpsyW4wfLXiZKt2sbPmrjohGeW9t0HR3RJtkyQs06kefMyr4pOmpk2MXK7vQNKpR2inuDF1K2qJ+BL9oc7x1IRBb+hAGN1R09g6MkZOmyV46b2cvl1/yQLjssx9sA+TFE5IZfjvic28q/f/yWHS1U1nk/qssnsgYgGrZwD9dSJtU5PmrlPPvjBV9A9Zy6Shyv+coocf9MG7v3693RLTVAMJTxueWSYsjXkfGFKztN9JdsIqZuwjWtvtm6UFptfTQzClcZEeG0FpDpJbnLEuENRkqM7YZUka6uZMC2TAlLRRguO4HkTIEVjsHo2c1BVXMM4+iZrWnCaTXyuJmjOE/ICxkDeNxQ9oYeEUxdNk7+85hI6Oh4ivnsfQanGPC9l7SNlvvPDTfTl83R054ltBoGkjWF2vvHxBTWCBKLkPJH6eJ2ffukm3vyuE6Em2D05Fp0zl6kDL5CbP3m7bhqHqnUY30OdYq2jkjwrBG8yo1AVbR9Ro5MQAm2NqGnSb1Ung9G0jX414uET1o4gZp0Ha9fiefkRzwvRpMFkV50YeNw2ecg5S6lUyljOYhrMiMwL5MKAfC6PqKMWReQCH5ONhEZEMWLUN0KHh/SGwswiujCnnH7JPK0euEsOrXsGrQXYiofDZ2h7zPOP66ZuhZHISWJNi3dgFfHEqCeKZ5S851Hwoeh79ASxPnPLvcT1ETEdAg97FE5YxqxTimz8wxZ6wikoeerWkTgYjxv7DsQ1ljVoaxJdO7/BNttJmdD0lnlpoZ5NFrNOMEtUkKyhnZzXNQ5wkOUy6Qb4UjwQmHzDivtNXnQr0RIgTVNyuZD3/d0/cMYZp0mYyxgDzjmCMGTt7Xfy6U9+llyQY8kxi2Xo0CFNavVMYOIRIzgHUaI6Eiv76/BMmOOOzz+O5wSCbhKbZtOdjahIiKpK4gTrjMapzWyz52EaaXez5OGZRsu0tRgs/7ZjCpec+GZkGOwOh/9gQmSQaYsLbN1+D08OPaHG7yByjsRCbC1WNRu4j8kCkfbKFqYxAqo5nNY0mNsu+0nWtt4wQ7a5BSEDNCULXX3pIJTu/Uc1QUXTuy30Ohq7FyaNsm6rBTh+8MNvyqWXveCoufHnPvsleqf0cMNPfiAgXHThC+jOdZILfcaHSw0bqwSeR09PN/tLVdI4wmRDvbSYy5PP50jTlHKlhMvqrOoEgjAkl8urU0e5PN5gZ7SDIlk43NnRSSWucfHxl/Ca535EqyWkJ5cR3kUhTuHfNj6f7aUyRurYBviY94uNBmulnJRxOJxC4AXk/Q4qcYXExhOTCoFi0KmiQjkpQ3MouAgFr2OCAdSEdUSl4PfQ403bATDAigycO28tbi3QFy54OjRFmw1/o21JAXjGo1Qd58VXXiGXXvYCyuUKb37j29m86Sm6OrswnkepPM6hg0N8YM375fwLVvH7W/7AZS+8lLHRcbZsfppLrliVQQieSL1a44+//4OuWLGcxYsXih/4eGJ48skn2bZ1q3Z3drHq0vPEC3zUKZ7vs2njJrY8s0VzYY4zz1tFV3c3IiKeZ0itbQxuVx575Ands2eIxT0nURl0smVkr3754U9J7CICz2eodoi7d65l5ewTZUnfsfga6P7yAR498BDOOTw/4KyFqyjQje/5sr90QNcN3seJM05mWm62oD4mEygP7b1Lym5Yz5h3tnTJNFUM5WiMJw8/gHWZYjWhIVT8vPQm03IrtgIsZ8OkYaZ87TItnjjrFTs68wPamZsRd+amp5356Wlnbnra2zE7hVz6L++/zqqqHRwcspe/8CV2SvcsCzmbYY9eevdd91pVtZVyxWpjrdE73/Ee+9tf39z6WlXtFz//Zfued/7jpO+pqh0ZGbGnnXi6fceb3vGsn5XGS/bk5afYT3/s08/6Wfu/pzY9Y+fOnm+//oKb04NXq/34uT+0jY6PNPtn0msu/4zd/x6b1t6n6fg/aLrvLZp+eNX1tiM/xX7n5b9MD75N08Nv1bT8NrWvO+n99iOXfiXd9xZNB6/WdMer1T5xldoHV6tdMfNc+9lLb7JP/7XazS/T9OEr1d72fLXvO/FXNudPSQt+f1rw+9KC3xcXgil6zvR3bPnVc7TYLnc/8zGrvTf+RqrPm/uOh3Ne97x6OqamyZ4QcM7hmzx3rl1LVH83AwP9/Oo3P2PXzkG2btvC7bfeLt/42jf4/Of+ldmzZ7Ng4Tw+et0neXjdA5pGyGc+9wl27tjNZz/zWepRnfHREj/6yfd55uktvOsd72ZsbJRrPvgvXHDRBVz0ghfw05/exO4r/pI4SkCE6z5xHStPWMHZ563iipe8hKge87HrPsEZZ57BhRedz5133MXtd9zG619/NUuPXcKqMy+iuG+e7DoA88xpfOKMW+gMuthX38nO5EH5u0Xv1Cf37uELD11Lf8d0rj7mA5zVfSUvWHQ/5xau4O5nnpEbd36RsfoYpyw8ldfPfBO3b32cn23/unT6U7h6yYdYN/iwnjX3XLm866X84PFf8rMDn5Qp4TyuXvw1js3/Bb256QzXdxOYHKnGrtufpX25OQ9fsU6q7aPsfYBVLJe1QG9+9u87c9P/spocVoM3afpsZ6GT++5/UK+47KXyuje8miWLl7HkmKWceurzOP/859HT08c1a9bw+S98icHBcb7+tW/pjl1P8dY3/T0Ad9xxD5//188qIF/6168DMDg4wgknnUI+X2DhouMAePihh1kwfwFnnPk8wlyBQj5Pb880HR6uEMeJDEyfyZNPPMU1H/oAX/nitwgCn69+5Zv89Oc/4iUvfgU9/RWiQx5BNJf9o9DLMfQXj6E7QLYMb+fMWRfryCB86J5/5k+7v0dHOE0un/YOrcaWebnlVIbgjr238+PNX9B82CtvO+7D+vT+mA8+9DY2Dd+tp0y/RJiH7qntYWnHWewZQqt+Kgu6nsus4nEEtoutpfU6Fg3iS9Dsp5Op+YUyo3js7xpbGlpVYT+bX3aNhWtZ2n/2zXvLD5cOVZ7qaJFAs5EUVGtVYhfzh1t/xR9u/RW+dLJgwXz92je+LccddxJz5s7nuWeeQXd3H/feex+HBg8CAccet0IB2bBhI55XoLejV1esOEGGh1Omz5jFG9/0FkSE0dFR3vKmd7J8xfF87l8/weHDNQYHB4miOh2dU9i4cZMUigWKxRzr1j1G4BdZecLJjAyn7NyxiyXzlzMwbS6bn9mq6cEuif1uPZwekq/teg1lO4zBEDHKp/r/wObBhA0jDwGwtG8l+XQaG4YfJuf1M1JFnh55Ek88VvSdoblkDk+OP82W8ScE0GO7z2akDIejQZlXPI/dI3BMuIpl0y6hWk95bOgBfn7wnyV1NQ29IoB6EgbTcseOntB12e+zgvxqd0QUJLqa1d5n7z9r7/nz/vHmYjDlZbVkJBGM7xlDPa6zYOE8Tj75ZEmcJfQD6rUaxY6CpIlHVFceeughps+YQa1qdWhoWBYsmi/VclWnTp0p+/fFunnTUzgLYgzGBIyP1fn0Jz/Jbbf+ge7ubqJ6zKGDg/zbL3/P9m3jvPlNr2TtXX/ikhdcwRe+8D3Z8swWCoVuRkccjz7yON3FXu3qnCqbN21ny5btnHzyCeqsz6aNm8UvzaRcgC3xU7qhdCeCIXUR04vzKZc7qRnHsT1nS84LuGjaOymVkPXj9zCnYwW7x2FnZTNWHXFqZaQMxFP1vIHXUHZDsrLwEvaV4EBtB3Gum0NU5Ds7XsfhZCuBFIhchZH6PgKTz2rDktop4SJ/Tn7lzW97SA5k5kfsUQoy2bWYUTzhK4P19S/bPnqv8U0OpxbfF6772Gc47bRVjI+P43k+4mVZcVxP2LtvKz/5yfc59+wLqdasLFl8Er/5zT1c/53Py8DAXMrlOtu3byPnFxgvjfPQgw/p7DnHyZve9D7+9up3oU7wA+Gdf/c6xsfKTJ/h8/4PfIr3Y+npnoJ1HoP797Fo4bGAYdOG9axYvlKmzZjL1vvuZKQ0pCedfBodXQV2bd8FpX7IwcF4B4JS9LpxnmMkOsSjpTs4tXAlfzXl65ip4Fu4b/Qe7hv5Me/qvo9DtYRD0TYC08X20noeGrmbY3Nn88qBz5M6GIkth6Um64fXckzhYhZ6q1g99SZiqqjNEXv7+fbuC7QcjxKYHHVX9+Z3nOYWdJzy5SPNz6QDuImrLKwxP9r0V3deMP/R2weDzedHdjyOk9ibP2+eHBrcz40//m62xKZRAjYCY+Mj3PiTH+rggUP8/pab6ev7Z1mwcAlpYrn19tuBkCiNZN/efer7Pqjh4x+9jt27djF3/gJsquTzOQYPHODB+x/RT3/iI7zw8heJ5/s4p1iXYgz85IYbOGfVKoaHh3hq81ZdvHgRN3z/m/LQQw8Sejn27NjDd779dbnvjw9yXP49bLK3y0Pl6zUvPY05VUogcMOed7N9yiP0ygIcKYfSDdw38mMtmG7uLX1Vhuq7tJyMEnp5qskIn37m+Zzcd4kYzdETzuCcng9RsYc5FG3lB7uu5uz+N5I3A1jnCE2RneN3MRodJO91kmhk+3NLwqVd5978sQ3PuSfT/qvsn606Nr3zq4/92XMfG/nxPU+P/NH6Jm+cplSjSmtEV3vVwGIJTZ58Pk+aplTjCiYbaqehlyeyEYKhM98lnjHqNSbtVqJSI71vbtozUqBXa9QbyX8gPjlC8hh8uuhtpeVdYTfWJVpLqxl3s1CgUh+jomXp9Wcys3MRT5fuVoslMD5WE7EkqmKxGlOzY42p/DZLnEwXKFqzowg+Rb+HyJVZ2n2+LO+6mJH4MKmrsaR7FYvNxWyKbuSGPa9Rj5DIlbJpKdJcu+SRM50qIhppXc8deKteMPMdZ75/3exH1qDm2iO4cc/eosSN3k1cZS9bdN23Hh/62euGou2RL4Ev5s8sHGskG67RN+B5fqtko86R7fR0ZGwGAfUkkJwWwx568lPo7eyTgZ4Bpk+ZxpTufmZMH2DqtH76BnronNJBd18PhWJAEAbkwxwmNcQjFjfuSEaU6qFExw5EUhtPqVQsY7UKI5XD2NSnmta1VC9LJa1Rjsap2gpVO0Jdy1TjErV0nJobpe7GiF0Zq4k6jVFxVO2wvHruDZxUuJLxKFvakgocdPfxswNvZCjaqYGEHEGIzg7BCLHWk8WdZ+fOH3jrZ7/y1OXvWsUafy3Xpv+JVYYqcI2879hL++6t/viBJ4ZuWpzaOM0AkmcPk5s0Wb05qKKxM9hIQN7rojfsZ2phLjO658ns3tnMnjKDqVP66O3qIl8IMTlwxpE4S93GxC4lThKixFKvp6SRYiNHvea0Xq1LtRpRq0XEcV0r9TL1uEpsYxJbI3ExVhJxmtAcvNBYTTtpBIBTxboYS4LVmJgaiauq1TqJRqQukpn5ZYSmA+eyfCSlxoH6Rk1cjE+IZtPwWsNaaUSMDmeL/rTwBdP/ccPKzovOeeTJB8azyEf0P3EAbaZoxc/Pe/Lwv/1x88hv8SRs7tdtmy/d2D3QWJRjxMOXgnQG/fQEM+gJptERdpM3ecSAMzF1W6aSjFGKxrUSVanV6xInsVqnjYqqabZzNgZEBmSFx7aqg2iDfmFxkqqKE0eqzeDCYRvcHdcorbjGwinbwroUbWeuqU5ay5VBbrGraHMqe0O8hCaPEdOYMDaxZjKbEWXIBiQ68xfT3x2dM/PNz3vvQ32PHc30/IfMk+aVecXS775h4+hvvrF57I9xTopGcWbS9s0WO87DNznyXreEksuYk7ZG7GokLpLUJupAmmL1jFFPstXmRjwx0uwkl7a9Y9lkRlpV54ku3GxZs2uNS22OBdQWGbOxO3sya2diFHaDsphRZp1O0AkbY3kEaef6NWKPiYNt345oEGmsK4pcTc+d+qbg7P7XvOza9StuXL1avZtuEvvf2qa6atUaf+3aa9NXLL3+fZvGfvPRzSN/iANTyI46wxfbJ5K27L06leZqK894Km1zqCfVMRv0YWljsGYUyEnruFTaLWyLPNOY4MyzRtQ2afY60e2pbW3UPLukMom9LG0bOFSlrSNoYlNU27sRJJvKi0tcXc+e+rrgedNe9+YPPXHCV9esut2/du356X9rmyrAzp1r3Wpu9H5y+K/v+os57y+ruEuGoq1G0dSIbyY4u20UaiTThkZkoK1VOw17LK2uQVFRmeAWuNbvNtbzyEQPWuMnLQE0rW+DFDuxNUkmmJra6mmevE2pndTRLKdOWunyrPKYyJGcqMZ8bhHxTECiSWLED5/X/3rv9Ckvf+t160/5yipu96/f+e8L/z88AICN3KSrWe3dcPhD91ww51+eCf3CReX0QEc9HUsNoUjbitH/4KNtt/bEVKNs3p22l07liAVU0tJUaY7ib7LBJlb3aXPZ0KQJ43r0Pq3WDbLyH79unUS0ak09ER8wGrmqnZpbnDt72hsPn9r/l6+6bv0p38vM92v/Q+H/pw4gO4SNuoo1/m8Ov+3xSxd89Ledfv9yRReX00FjiRIRX0VMdhhyVPv2Z01d+4rAo5hGETFZaNHS3HZTcYQmy8RjPnsHZPsof52k2tltlaNQLye61sUYRLysx05wiatb34Th8p6LvTOnvvq2U3qvXP0vjy+5axW3/6eF/x/TP/9MjqBr1PzVj77/ln3RY+/ZV3503sH6MySukoh46hFIq79jQqel2TyS5RNHSkfbqTOT9yxPXpmGanuz1KQdN43Vm9p6Qtc25KttLfdkrk3buvP2horJqwsz22c1dY7U5LyuYHbxJBYVz959TNfZH//CpvO+5NS25PNfkel/6QCA5sJ6BfTTzx2d8uDIL18/WNn46uH4mRUj0U5KySCxqym4tGUnmvGEHHX/CmImto63+bbJW4saPmRSr9qkmQraxtXTtlCn7a9kYredtO8DO+qSFm3mD0bw/JzXKT3hTPpzS5iRP37Tgq7Tv3tK14Xf/Nv7ZRiQNayRa4/YlPq/5QCODFMBvrNK83eP/Pa8sXj3JUO1rReWokOLIjdWiGyZ1NWyRjZpj2SU9tBF2kwHriFqaW2pnLxA4gjzoa7dGGXckOZqQWkBV60RVogxk3eMtchrbdSTbLM3Oa9IznTREUyt9oVzt/UE826dEa64+bj8c+5+4zqpwsT+5f+uHP/bB9BUvVVc47Wn2N9ZpfnHhu+ZP54OL0q0MtdqfVqaxp1emHEGnHMY4xBjxLnGlE0RdZIag6DOaDagPuvaAYsnvhNRY50KJlvinOUBoupUPfEVT02Wihvr1Jps0B1iHChWLEaNZlMLndrG+nmDybrQjXPgiziHQVMjYGqdYd/BnD915xQzsPWsGYt3XXqLRJND9Gvs0bLb/y8+ZDU3eqtY4/N/8cdqbvRWc6P3P6+4/8tuwNEfcw1rZCMr5OCqDf+pxy+X90tn50z9P0/k5zEwcEiX37RBm37vf/Uz/D+JSG6BmLxl7QAAAABJRU5ErkJggg==';

  const normalize = value => {
    try {
      const u = new URL(value, location.href);
      if (/\.(?:m3u8|mp4|webm)(?:$|[?#])/i.test(u.href)) return u.href;
      if (/^video[0-9]+\.videa\.hu$/i.test(u.hostname) && /^\/static\/(?:w)?\d+p\//i.test(u.pathname)) return u.href;
      return null;
    } catch { return null; }
  };
  const pageTitle = () => {
    const video = document.querySelector('video[title], video[aria-label], meta[property="og:title"]');
    const metaTitle = document.querySelector('meta[property="og:title"], meta[name="twitter:title"]')?.content;
    const value = metaTitle || video?.getAttribute('title') || video?.getAttribute('aria-label') || document.title || '';
    return String(value).replace(/\\s+/g, ' ').trim().slice(0, 180);
  };
  const sendToStreamWelder = (url, title) => {
    if (typeof GM_xmlhttpRequest !== 'function') return;
    const type = /\.mp4(?:$|[?#])/i.test(url) ? 'MP4' : (/\.webm(?:$|[?#])/i.test(url) || /^video[0-9]+\.videa\.hu$/i.test(new URL(url).hostname) ? 'WEBM' : 'M3U8');
    GM_xmlhttpRequest({
      method: 'POST',
      url: 'http://127.0.0.1:18473/' + (type === 'MP4' ? 'video' : 'm3u8'),
      headers: {'Content-Type':'application/json; charset=utf-8','X-StreamWelder-Key':'56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf'},
      data: JSON.stringify({url, title, type, referer: type === 'WEBM' ? 'https://videa.hu/' : location.href, origin: type === 'WEBM' ? 'https://videa.hu' : location.origin, userAgent: navigator.userAgent}),
      timeout: 1800,
      onload: response => { if (response.status !== 200) console.debug('StreamWelder bridge:', response.status); },
      onerror: () => {},
      ontimeout: () => {}
    });
  };
  const add = (value, source='Network request') => {
    const url = normalize(value);
    if (!url || found.has(url)) return;
    const title = pageTitle();
    found.set(url, {url, source, title, type: /\.mp4(?:$|[?#])/i.test(url) ? 'MP4' : (/\.webm(?:$|[?#])/i.test(url) || /^video[0-9]+\.videa\.hu$/i.test(new URL(url).hostname) ? 'WEBM' : 'M3U8'), time: Date.now()});
    updateUI();
  };
  const scan = () => {
    try {
      for (const e of performance.getEntriesByType('resource')) add(e.name);
      document.querySelectorAll('video, source').forEach(el => {
        add(el.currentSrc); add(el.src);
      });
    } catch {}
  };
  const feedbackText = text => {
    if (!feedback) return;
    feedback.textContent = text;
    feedback.classList.add('sf-show');
    clearTimeout(feedback._timer);
    feedback._timer = setTimeout(() => feedback.classList.remove('sf-show'), 1800);
  };
  const copy = async (url, title = pageTitle()) => {
    try {
      if (typeof GM_setClipboard === 'function') {
        GM_setClipboard(url, 'text');
      } else if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(url);
      } else {
        throw new Error('clipboard unavailable');
      }
      sendToStreamWelder(url, title);
      feedbackText('Video link copied and sent to StreamWelder ✓');
    } catch {
      feedbackText('Copy failed');
    }
  };
  const closeChooser = () => { if (chooser) chooser.remove(); chooser = null; };
  const choose = () => {
    closeChooser();
    chooser = document.createElement('div'); chooser.id = 'streamwelder-chooser';
    const head = document.createElement('div'); head.className = 'sf-head';
    head.textContent = `Detected video links (${found.size})`;
    const close = document.createElement('button'); close.className = 'sf-close'; close.textContent = '×';
    close.onclick = closeChooser; head.appendChild(close); chooser.appendChild(head);
    [...found.values()].reverse().forEach((item, index) => {
      const row = document.createElement('button'); row.className = 'sf-choice';
      const host = (() => { try { return new URL(item.url).host; } catch { return 'M3U8'; } })();
      const path = (() => { try { return new URL(item.url).pathname.split('/').filter(Boolean).slice(-2).join('/'); } catch { return item.url; } })();
      row.innerHTML = `<span class="sf-num">${index+1}</span><span class="sf-details"><b>${host}</b><small>${path || 'video source'}</small></span><span class="sf-copy">Copy</span>`;
      row.title = item.url;
      row.addEventListener('click', () => { copy(item.url, item.title); closeChooser(); });
      chooser.appendChild(row);
    });
    document.body.appendChild(chooser);
    if (button) {
      const rect = button.getBoundingClientRect();
      const width = Math.min(360, window.innerWidth - 32);
      const left = Math.max(16, Math.min(window.innerWidth - width - 16, rect.left + rect.width - width));
      const top = Math.max(16, Math.min(window.innerHeight - 120, rect.top - Math.min(chooser.offsetHeight, window.innerHeight * .55) - 10));
      chooser.style.left = `${left}px`; chooser.style.top = `${top}px`;
      chooser.style.right = 'auto'; chooser.style.bottom = 'auto';
    }
  };
  const updateUI = () => {
    if (!document.body) return;
    if (!button) {
      const style = document.createElement('style');
      style.textContent = `#streamwelder-float{position:fixed;right:22px;bottom:22px;z-index:2147483647;width:58px;height:58px;border:0;border-radius:50%;background:#df347c;box-shadow:0 5px 22px #0005;display:none;align-items:center;justify-content:center;cursor:grab;padding:9px;touch-action:none;user-select:none}#streamwelder-float.sf-dragging{cursor:grabbing;opacity:.88}#streamwelder-float img{width:100%;height:100%;object-fit:contain}#streamwelder-count{position:absolute;right:-4px;top:-5px;min-width:20px;height:20px;border-radius:12px;background:#24242b;color:white;font: bold 12px Arial;display:flex;align-items:center;justify-content:center;padding:0 4px;border:2px solid white}#streamwelder-feedback{position:fixed;right:22px;bottom:90px;z-index:2147483647;background:#24242b;color:white;padding:10px 14px;border-radius:10px;font:13px Arial;opacity:0;transform:translateY(6px);transition:.18s;pointer-events:none}#streamwelder-feedback.sf-show{opacity:1;transform:none}#streamwelder-chooser{position:fixed;right:22px;bottom:92px;z-index:2147483647;width:min(360px,calc(100vw - 32px));max-height:55vh;overflow:auto;background:#202128;color:#fff;border:1px solid #555;border-radius:14px;box-shadow:0 8px 32px #0008;padding:10px;font:13px Arial}#streamwelder-chooser .sf-head{font-weight:bold;padding:7px 5px 12px;display:flex;justify-content:space-between;align-items:center}#streamwelder-chooser .sf-close{background:none;color:#fff;border:0;font-size:23px;cursor:pointer}#streamwelder-chooser .sf-choice{display:flex;align-items:center;gap:9px;width:100%;text-align:left;background:#30323b;color:white;border:0;border-radius:9px;padding:10px;margin:5px 0;cursor:pointer}#streamwelder-chooser .sf-choice:hover{background:#414451}#streamwelder-chooser .sf-num{background:#df347c;border-radius:50%;width:23px;height:23px;display:grid;place-items:center;flex:none}#streamwelder-chooser .sf-details{min-width:0;flex:1;display:flex;flex-direction:column;gap:4px}#streamwelder-chooser small{opacity:.7;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#streamwelder-chooser .sf-copy{color:#ff8fbd;font-weight:bold}`;
      (document.head || document.documentElement).appendChild(style);
      button = document.createElement('button'); button.id = 'streamwelder-float';
      button.title = 'StreamWelder – video links'; button.setAttribute('aria-label','StreamWelder video links');
      const img = document.createElement('img'); img.src = ICON_DATA; img.alt = 'StreamWelder'; button.appendChild(img);
      badge = document.createElement('span'); badge.id = 'streamwelder-count'; button.appendChild(badge);
      let dragState = null;
      const savedPosition = (() => { try { return JSON.parse(localStorage.getItem('streamwelder-button-position') || 'null'); } catch { return null; } })();
      if (savedPosition && Number.isFinite(savedPosition.left) && Number.isFinite(savedPosition.top)) {
        const left = Math.max(0, Math.min(window.innerWidth - 58, savedPosition.left));
        const top = Math.max(0, Math.min(window.innerHeight - 58, savedPosition.top));
        button.style.left = `${left}px`; button.style.top = `${top}px`;
        button.style.right = 'auto'; button.style.bottom = 'auto';
      }
      const finishDrag = event => {
        if (!dragState || (event && event.pointerId !== undefined && dragState.pointerId !== event.pointerId)) return;
        if (dragState.moved) {
          suppressNextClick = true;
          try { localStorage.setItem('streamwelder-button-position', JSON.stringify({left:button.getBoundingClientRect().left,top:button.getBoundingClientRect().top})); } catch {}
          setTimeout(() => { suppressNextClick = false; }, 250);
        }
        dragState = null;
        button.classList.remove('sf-dragging');
      };
      button.addEventListener('pointerdown', event => {
        if (event.button !== 0) return;
        event.preventDefault();
        event.stopPropagation();
        const rect = button.getBoundingClientRect();
        dragState = {pointerId:event.pointerId,startX:event.clientX,startY:event.clientY,left:rect.left,top:rect.top,moved:false};
        try { button.setPointerCapture(event.pointerId); } catch {}
      }, true);
      document.addEventListener('pointermove', event => {
        if (!dragState || dragState.pointerId !== event.pointerId) return;
        const dx = event.clientX - dragState.startX, dy = event.clientY - dragState.startY;
        if (!dragState.moved && Math.hypot(dx,dy) < 4) return;
        event.preventDefault();
        event.stopPropagation();
        dragState.moved = true;
        button.classList.add('sf-dragging');
        const left = Math.max(0, Math.min(window.innerWidth - button.offsetWidth, dragState.left + dx));
        const top = Math.max(0, Math.min(window.innerHeight - button.offsetHeight, dragState.top + dy));
        button.style.left = `${left}px`; button.style.top = `${top}px`;
        button.style.right = 'auto'; button.style.bottom = 'auto';
      }, true);
      document.addEventListener('pointerup', finishDrag, true);
      document.addEventListener('pointercancel', finishDrag, true);
      window.addEventListener('blur', () => finishDrag(null));
      button.addEventListener('click', () => {
        if (suppressNextClick) return;
        const items = [...found.values()];
        if (items.length === 1) copy(items[0].url, items[0].title); else if (items.length > 1) choose();
      });
      document.body.appendChild(button);
      feedback = document.createElement('div'); feedback.id = 'streamwelder-feedback'; feedback.textContent=''; document.body.appendChild(feedback);
    }
    badge.textContent = found.size > 99 ? '99+' : String(found.size);
    button.style.display = found.size ? 'flex' : 'none';
    if (chooser?.isConnected) {
      const wasOpen = true; if (wasOpen) choose();
    }
  };
  const init = () => {
    scan();
    if (!document.body) { requestAnimationFrame(init); return; }
    updateUI();
    const observer = new MutationObserver(() => scan());
    observer.observe(document.documentElement, {childList:true,subtree:true,attributes:true,attributeFilter:['src']});
    setInterval(() => { const now=Date.now(); if(now-lastScan>900){lastScan=now;scan();} }, 1000);
    window.addEventListener('load', scan, {once:true});
  };
  init();
})();
