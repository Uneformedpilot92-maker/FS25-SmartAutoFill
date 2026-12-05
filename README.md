# Smart AutoFill

Mod for Farming Simulator 25 · PC · Single-player · v0.7.1.0

Smart AutoFill carica automaticamente materiali sfusi e liquidi su rimorchi, container IT-Runner e cisterne compatibili, anche sganciati. Puoi scegliere un prodotto per ogni compartimento e salvare le impostazioni per partita.

## Installazione

1. Scarica `FS25_SmartAutoFill.zip` dalla sezione **Releases** del repository.
2. Copia lo ZIP, ancora compresso, in `Documents/My Games/FarmingSimulator2025/mods` e attiva la mod nella partita.
3. Premi **Ctrl sinistro + Alt sinistro + F**. Scegli un mezzo, un compartimento e il prodotto. Premi **Applica e salva scelte** per memorizzare la configurazione.

Dopo il caricamento di una partita, premi **Attiva** per riprendere l’autofill. Dopo lo scarico, il compartimento attende 60 secondi prima di poter ricaricare. Il conto alla rovescia compare sopra il tachimetro mentre sei a bordo di un veicolo.

Il mezzo deve trovarsi nel punto di carico di una stazione compatibile con scorte disponibili. Il menu mostra i rimorchi, container e cisterne acquistati dalla fattoria che la mod riconosce. Le funzioni di carico riguardano sfusi e liquidi, come frumento, latte e liquame.

## English

Smart AutoFill loads bulk materials and liquids into compatible trailers, hooklift containers and tanks, including detached units. Choose a product for each compartment and save your choices per savegame. A 60-second cooldown after unloading appears above the speedometer when you are driving.

Download `FS25_SmartAutoFill.zip` from **Releases**, place the ZIP in your Farming Simulator 25 `mods` folder and enable it for your save. Open the menu with **Left Ctrl + Left Alt + F**. Enable autofill again after loading a save. The recipient must be inside a compatible loading point with stock available.

## Sviluppo / Development

```text
python -m pip install -r requirements-dev.txt
python validate_package.py
python run_offline_tests.py
python build_release.py --output dist
```

Python serve per i test e per creare lo ZIP. Per segnalare un problema, indica versione di FS25 e della mod, modello del mezzo, prodotto e punto di carico, insieme alle righe pertinenti di `log.txt`. I test automatici simulano le API di FS25.
