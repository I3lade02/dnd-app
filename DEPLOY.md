# DEPLOY – jak Tabletop spustit a nasadit

> **Bezpečnost:** server na clusteru (a vůbec kdekoli, kam se dostane někdo cizí) **nikdy nespouštěj s `--dev`**.
> Režim `--dev` vytváří účty `dm`, `hrac1`–`hrac3` **bez hesel** a demo kampaň – je jen pro lokální testování.
> Do repozitáře `pi-cluster` (je veřejný) nikdy nedávej hesla, tokeny ani klíče.

Všechny skripty se spouštějí z kořene projektu (`~/dnd-app`). Godot 4.7.2 skripty hledají v
`/Applications/Godot.app`, `~/Downloads/Godot.app` nebo podle proměnné `GODOT=/cesta/k/Godot`.

---

## 0. Rychlý test (vývojový režim, jeden Mac)

```bash
scripts/run_local.sh            # server --dev + okna DM, hrac1, hrac2
scripts/run_local.sh --fresh    # totéž, ale se smazanými vývojovými daty (~/dnd-app-data-dev)
```

Bez serveru (jedno okno, DM ovládá všechny): spusť klienta a na přihlašovací obrazovce zvol
**„Hrát na tomto počítači“**, případně `"$GODOT" --path . -- --local`.

---

## 1. Lokálně na Macu pro opravdové hraní (kap. 13.1)

1. **Export webu:** `scripts/export_web.sh` → `build/web/` (preset „Web“, *Thread Support vypnuto* – není potřeba
   COOP/COEP hlaviček).
2. **Server:** `scripts/run_server.sh` → `ws://0.0.0.0:9080`, data v `~/dnd-app-data` (bez `--dev`).
   Jiný port / složka: `PORT=9081 DATA_DIR=~/jina-slozka scripts/run_server.sh`.
3. **Web:** v druhém terminálu `scripts/serve_web.sh` → <http://localhost:8060>
   (malý python server se správným MIME typem `application/wasm`). Stránka na portu 8060 se sama připojí
   na `ws://<stejný host>:9080`. Jinou adresu serveru lze vnutit: `http://…:8060/?ws=ws://host:9080`.
4. **Kamarádi ve stejné síti:** `http://<IP Macu>:8060`, IP zjistíš `ipconfig getifaddr en0`
   (`serve_web.sh` ji vypíše). macOS firewall se může zeptat na příchozí spojení pro **Godot** a **python** – povol.
5. **Kamarádi přes Tailscale** (jsou-li v tvém tailnetu): `http://<tailscale-jméno-Macu>:8060`.
6. **Registrace:** první účet si založí DM (jméno + heslo, min. 8 znaků), vytvoří kampaň a v záložce **Členové**
   vygeneruje zvací kód. Hráči se zaregistrují a v seznamu kampaní zadají kód.

Desktopový klient (místo prohlížeče): `scripts/export_mac.sh` → `build/mac/Tabletop.zip` (nepodepsaný – první
spuštění pravým tlačítkem → Otevřít). Adresu serveru zadáš na přihlašovací obrazovce.

---

## 2. k3s cluster (Raspberry Pi, kap. 13.2–13.3)

### 2.1 Co je připraveno

| Soubor | Účel |
|---|---|
| `export_presets.cfg` | presety **Web**, **Linux Server** (arm64, dedicated server, `build/server/dnd_server.arm64` + `.pck`), **macOS** |
| `deploy/Dockerfile.server` | `debian:trixie-slim`, uživatel uid 1000, port 9080, data `/data` |
| `deploy/Dockerfile.web` | `nginx:alpine` se statickým klientem |
| `deploy/nginx.conf` | port 8080, MIME `.wasm`, proxy `/ws` → `127.0.0.1:9080` (timeout 3600 s) |
| `deploy/k8s/*.yaml` | namespace `dnd`, PVC `dnd-data` (local-path 1Gi), Deployment `dnd` (Recreate, 2 kontejnery), Service, Ingress (Tailscale) |
| `deploy/build_images.sh` | export + `docker buildx --platform linux/arm64`; push do GHCR nebo `--save` do tar |
| `deploy/nahraj.sh` | image z Dockeru na uzel a import do k3s |
| `deploy/deploy.sh` | `kubectl apply` + `rollout status` + výpis URL |

### 2.2 Postup

Appka běží na jednom uzlu (`node4`, tam má i data) a `deployment.yaml` má `imagePullPolicy: Never`. Uzel si tedy image
**odnikud nestáhne**, musí na něm být naimportovaná.

```bash
# 1) Docker Desktop běží. Export + build (tag = git short sha, uloží se do build/IMAGE_TAG):
deploy/build_images.sh --save        # bez registru; bez --save se image navíc pushnou do GHCR (docker login ghcr.io zadáš sám)
# 2) Image na uzel – zkopíruje a naimportuje, heslo pro sudo zadáš sám. Uzel stačí uvést poprvé:
deploy/nahraj.sh --uzel=uzivatel@node4
# 3) Nasazení (kubectl nastavený na cluster přes Tailscale):
deploy/deploy.sh
```

`deploy.sh` nejdřív zkušebním podem ověří, že image na uzlu jsou. Když chybí, skončí hned a běžící verze zůstane.

### 2.3 Kdyby se image měly stahovat z GHCR

Balíčky `dnd-web` a `dnd-server` jsou teď soukromé. Cluster by k nim potřeboval `imagePullSecret`, nebo by se musely na GitHubu
zveřejnit (nejde vzít zpátky). V `deploy/k8s/deployment.yaml` by se pak `imagePullPolicy` změnilo na `IfNotPresent`.

### 2.4 Když kubectl na Macu nemáš

Zkopíruj manifesty do `~/pi-cluster/k8s/dnd/` (v `deployment.yaml` nahraď `IMAGE_TAG` skutečným tagem) a aplikuj je
stejně jako ostatní aplikace – Ansiblem, nebo na node1: `sudo k3s kubectl apply -f k8s/dnd/` (heslo zadáš sám).
Do `pi-cluster` necommituj nic tajného – tyto manifesty žádná tajemství neobsahují.

### 2.5 Ověření

```bash
kubectl -n dnd get pods
kubectl -n dnd logs deploy/dnd -c server
kubectl -n dnd logs deploy/dnd -c web
kubectl -n dnd get ingress dnd
```
Aplikace: `https://dnd.<tvůj-tailnet>.ts.net` (jen zařízení v tailnetu). Klient se připojí na `wss://<host>/ws`.
V logu serveru **nesmí** být řádek „POZOR: režim --dev“.

### 2.6 Aktualizace na novou verzi

```bash
git pull                          # nebo nové změny lokálně
deploy/build_images.sh --save     # nový tag z git sha
deploy/nahraj.sh                  # image na uzel (bez toho pod skončí na ErrImageNeverPull)
deploy/deploy.sh                  # Recreate: krátký výpadek (~10 s), klienti se sami připojí znovu
```

### 2.7 Záloha a obnova dat

**Noční zálohy na jiný uzel** (data jsou jen na disku node4 – když odejde, bez zálohy je kampaň pryč):

```bash
deploy/zaloha.sh nasad      # jednou: příjemce záloh na node5 + CronJob na node4 (každý den 4:23)
deploy/zaloha.sh ted        # vyzkoušet hned
deploy/zaloha.sh seznam     # co je uložené
deploy/zaloha.sh stahni     # nejnovější zálohu na Mac do ~/dnd-zalohy
deploy/zaloha.sh obnov ~/dnd-zalohy/dnd-….tar.gz   # obnova (server mezitím stojí, ptá se na potvrzení)
```

- Zůstává 14 posledních denních záloh a k nim 8 pondělních. Archiv obsahuje účty (hesla jen jako hash), kampaně,
  logy událostí a obrázky map. **Přihlašovací tokeny v něm nejsou** – po obnově se každý přihlásí heslem.
- CronJob čte data jen pro čtení a server kvůli němu nestojí. Data jdou přímo mezi dvěma Pody, síťová politika
  jiný provoz nepustí. Používá se oficiální image `busybox:1.37.0` (uzly si ho stáhnou z Docker Hubu).
- Obnova stará data nemaže, přesune je do `/data/pred-obnovou-<datum>`.
- Uzly se dají změnit v `deploy/zaloha/zaloha.yaml` (`kubernetes.io/hostname`). `deploy/deploy.sh` zálohy nenasazuje.
- Zálohy jsou pořád ve stejném bytě a na SD kartách. Občas si jednu stáhni na Mac.

**Ručně bez CronJobu:**

```bash
POD=$(kubectl -n dnd get pod -l app=dnd -o jsonpath='{.items[0].metadata.name}')
kubectl -n dnd cp -c server "$POD":/data ./dnd-backup-$(date +%F)     # záloha
kubectl -n dnd cp -c server ./dnd-backup-2026-12-18/. "$POD":/data    # obnova (pak restart podu)
kubectl -n dnd rollout restart deploy/dnd
```
Záloha celého `/data` přes `kubectl cp` zahrnuje účty, kampaně, logy událostí i **obrázky map**
v `/data/assets/` a jejich `index.json`. Obnovuj je společně, v kampaních jsou jen odkazy na obrázky.
Zálohu ukládej mimo git. Přenos obrázků probíhá po částech přes stávající WebSocket, nginx se nemění.

Výchozí PVC `dnd-data` má 1 GiB. Při limitu 25 MiB na obrázek to obvykle stačí na desítky map.
Počítej i s logy a obrázky starších verzí map. Pro větší knihovnu můžeš před prvním nasazením
v `deploy/k8s/pvc.yaml` změnit `storage: 1Gi` na `storage: 5Gi`. U existujícího PVC nejdřív zazálohuj
data a zkontroluj `kubectl get storageclass local-path -o yaml`. Pokud třída i její ovladač podporují
[rozšíření svazku](https://kubernetes.io/docs/concepts/storage/persistent-volumes/#expanding-persistent-volumes-claims)
(`allowVolumeExpansion: true`), uprav stejný řádek a použij
`kubectl apply -f deploy/k8s/pvc.yaml`. Jinak naplánuj přesun na nový větší svazek a obnovu ze zálohy.
Původní svazek ponech, dokud neověříš data i načtení obrázků.

### 2.8 Návrat zpět (rollback)

```bash
deploy/deploy.sh --tag=<předchozí-tag>      # nebo: kubectl -n dnd rollout undo deploy/dnd
```
Úplné odstranění (smaže i data!): `kubectl delete namespace dnd`.

### 2.9 Veřejný přístup (Tailscale Funnel) – zatím vypnuto

V `deploy/k8s/ingress.yaml` je zakomentovaná anotace `tailscale.com/funnel: "true"`. Zapni ji **až po svém
rozhodnutí** a teprve když: server neběží s `--dev`, ověřil(a) jsi omezení pokusů o přihlášení
(10 chyb / 10 minut na jméno i IP) a máš zálohu dat.
