/*
================================================================================
DATABASE: Fabbrica di Babbo Natale - Sistema Gestione Letterine con AI
Autore: Andrea MArchi (MVP Microsoft)
Data: Dicembre 2024
Versione SQL Server: 2025
Descrizione: Sistema automatizzato per gestione letterine multilingua 
             con Azure OpenAI che genera messaggi direttamente nella lingua del bambino
================================================================================
*/

-- ============================================================================
-- PARTE 1: CREAZIONE DATABASE
-- ============================================================================

USE master;
GO

-- Elimina database se esiste (solo per testing)
IF EXISTS (SELECT name FROM sys.databases WHERE name = 'FabbricaBabboNatale')
BEGIN
    ALTER DATABASE FabbricaBabboNatale SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE FabbricaBabboNatale;
END
GO

-- Creazione database
CREATE DATABASE FabbricaBabboNatale
ON PRIMARY 
(
    NAME = N'FabbricaBabboNatale_Data',
    FILENAME = N'd:\SQLData\FabbricaBabboNatale1_Data.mdf',
    SIZE = 100MB,
    MAXSIZE = 1GB,
    FILEGROWTH = 10MB
)
LOG ON 
(
    NAME = N'FabbricaBabboNatale_Log',
    FILENAME = N'd:\SQLData\FabbricaBabboNatale_Log.ldf',
    SIZE = 50MB,
    MAXSIZE = 500MB,
    FILEGROWTH = 10MB
);
GO

USE FabbricaBabboNatale;
GO

-- ============================================================================
-- PARTE 2: TABELLE PRINCIPALI
-- ============================================================================

-- Tabella Lingue Supportate
CREATE TABLE Lingue (
    CodiceLingua CHAR(2) PRIMARY KEY,
    NomeLingua NVARCHAR(50) NOT NULL,
    NomeNativo NVARCHAR(50) NOT NULL,
    CodiceISO639 CHAR(5) NOT NULL, -- Per Azure OpenAI (es: it-IT, en-US)
    Attiva BIT DEFAULT 1,
    DataCreazione DATETIME DEFAULT GETDATE(),
    CONSTRAINT UQ_Lingue_ISO UNIQUE (CodiceISO639)
);
GO

-- Tabella Bambini
CREATE TABLE Bambini (
    IDBambino INT IDENTITY(1,1) PRIMARY KEY,
    Nome NVARCHAR(100) NOT NULL,
    Cognome NVARCHAR(100) NOT NULL,
    Email NVARCHAR(150) NOT NULL,
    DataNascita DATE NOT NULL,
    Eta AS DATEDIFF(YEAR, DataNascita, GETDATE()), -- Colonna calcolata (non persisted)
    Citta NVARCHAR(100) NOT NULL,
    Nazione NVARCHAR(100) NOT NULL,
    CodiceLingua CHAR(2) NOT NULL,
    PunteggioComportamento INT DEFAULT 50 CHECK (PunteggioComportamento BETWEEN 0 AND 100),
    StatoLista NVARCHAR(20) DEFAULT 'Incerto' CHECK (StatoLista IN ('Buono','Cattivo','Incerto')),
    DataRegistrazione DATETIME DEFAULT GETDATE(),
    UltimaValutazione DATETIME NULL,
    CONSTRAINT FK_Bambini_Lingue FOREIGN KEY (CodiceLingua) REFERENCES Lingue(CodiceLingua),
    CONSTRAINT UQ_Bambini_Email UNIQUE (Email)
);
GO

-- Indici per performance
CREATE NONCLUSTERED INDEX IX_Bambini_Lingua ON Bambini(CodiceLingua);
CREATE NONCLUSTERED INDEX IX_Bambini_StatoLista ON Bambini(StatoLista);
CREATE NONCLUSTERED INDEX IX_Bambini_Punteggio ON Bambini(PunteggioComportamento);
GO

-- Tabella Letterine
CREATE TABLE Letterine (
    IDLetterina INT IDENTITY(1,1) PRIMARY KEY,
    IDBambino INT NOT NULL,
    TestoRichiesta NVARCHAR(MAX) NOT NULL,
    NumeroRegaliRichiesti INT DEFAULT 0,
    DataRicezione DATETIME DEFAULT GETDATE(),
    Processata BIT DEFAULT 0,
    DataProcessazione DATETIME NULL,
    EmailInviata BIT DEFAULT 0,
    DataInvioEmail DATETIME NULL,
    CONSTRAINT FK_Letterine_Bambini FOREIGN KEY (IDBambino) REFERENCES Bambini(IDBambino) ON DELETE CASCADE
);
GO

CREATE NONCLUSTERED INDEX IX_Letterine_Bambino ON Letterine(IDBambino);
CREATE NONCLUSTERED INDEX IX_Letterine_Processata ON Letterine(Processata) WHERE Processata = 0;
CREATE NONCLUSTERED INDEX IX_Letterine_DataRicezione ON Letterine(DataRicezione DESC);
GO

-- Tabella Regali Richiesti
CREATE TABLE RegaliRichiesti (
    IDRegalo INT IDENTITY(1,1) PRIMARY KEY,
    IDLetterina INT NOT NULL,
    NomeRegalo NVARCHAR(200) NOT NULL,
    Categoria NVARCHAR(50) NULL,
    Priorita INT DEFAULT 1 CHECK (Priorita BETWEEN 1 AND 5),
    Approvato BIT NULL,
    MotivoRifiuto NVARCHAR(500) NULL,
    CONSTRAINT FK_Regali_Letterine FOREIGN KEY (IDLetterina) REFERENCES Letterine(IDLetterina) ON DELETE CASCADE
);
GO

CREATE NONCLUSTERED INDEX IX_Regali_Letterina ON RegaliRichiesti(IDLetterina);
CREATE NONCLUSTERED INDEX IX_Regali_Categoria ON RegaliRichiesti(Categoria);
GO

-- Tabella Registro Comportamenti
CREATE TABLE RegistroComportamenti (
    IDComportamento INT IDENTITY(1,1) PRIMARY KEY,
    IDBambino INT NOT NULL,
    TipoComportamento NVARCHAR(50) NOT NULL CHECK (TipoComportamento IN ('Positivo','Negativo')),
    DescrizioneAzione NVARCHAR(500) NOT NULL,
    PuntiAssegnati INT NOT NULL,
    DataAzione DATE NOT NULL,
    InseritoDa NVARCHAR(100) DEFAULT 'Sistema',
    Note NVARCHAR(MAX) NULL,
    DataInserimento DATETIME DEFAULT GETDATE(),
    CONSTRAINT FK_Comportamenti_Bambini FOREIGN KEY (IDBambino) REFERENCES Bambini(IDBambino) ON DELETE CASCADE
);
GO

CREATE NONCLUSTERED INDEX IX_Comportamenti_Bambino ON RegistroComportamenti(IDBambino);
CREATE NONCLUSTERED INDEX IX_Comportamenti_Data ON RegistroComportamenti(DataAzione DESC);
CREATE NONCLUSTERED INDEX IX_Comportamenti_Tipo ON RegistroComportamenti(TipoComportamento);
GO

-- Tabella Log Notifiche Email
CREATE TABLE LogNotifiche (
    IDNotifica INT IDENTITY(1,1) PRIMARY KEY,
    IDBambino INT NOT NULL,
    TipoNotifica NVARCHAR(50) NOT NULL CHECK (TipoNotifica IN ('ConfermaLetterina','ValutazioneComportamento','TrackingSlitta','AlertSpeciale')),
    Destinatario NVARCHAR(150) NOT NULL,
    Oggetto NVARCHAR(500) NOT NULL,
    CorpoMessaggio NVARCHAR(MAX) NOT NULL,
    LinguaUtilizzata CHAR(2) NOT NULL,
    PromptUsato NVARCHAR(MAX) NULL, -- Salva il prompt per debugging
    RispostaAI NVARCHAR(MAX) NULL, -- Salva risposta grezza AI
    StatoInvio NVARCHAR(20) DEFAULT 'Pending' CHECK (StatoInvio IN ('Pending','Generata','Sent','Failed','Annullata')),
    DataCreazione DATETIME DEFAULT GETDATE(),
    DataInvio DATETIME NULL,
    ErroreInvio NVARCHAR(MAX) NULL,
    CONSTRAINT FK_Log_Bambini FOREIGN KEY (IDBambino) REFERENCES Bambini(IDBambino),
    CONSTRAINT FK_Log_Lingue FOREIGN KEY (LinguaUtilizzata) REFERENCES Lingue(CodiceLingua)
);
GO

CREATE NONCLUSTERED INDEX IX_Log_Bambino ON LogNotifiche(IDBambino);
CREATE NONCLUSTERED INDEX IX_Log_Stato ON LogNotifiche(StatoInvio) WHERE StatoInvio = 'Pending';
CREATE NONCLUSTERED INDEX IX_Log_Tipo ON LogNotifiche(TipoNotifica);
CREATE NONCLUSTERED INDEX IX_Log_Data ON LogNotifiche(DataCreazione DESC);
GO



-- ============================================================================
-- PARTE 3: POPOLAMENTO LINGUE
-- ============================================================================

INSERT INTO Lingue (CodiceLingua, NomeLingua, NomeNativo, CodiceISO639, Attiva)
VALUES 
    ('IT', 'Italiano', 'Italiano', 'it-IT', 1),
    ('EN', 'Inglese', 'English', 'en-US', 1),
    ('FR', 'Francese', 'Français', 'fr-FR', 1),
    ('ES', 'Spagnolo', 'Español', 'es-ES', 1),
    ('DE', 'Tedesco', 'Deutsch', 'de-DE', 1),
    ('PT', 'Portoghese', 'Português', 'pt-PT', 1),
    ('NL', 'Olandese', 'Nederlands', 'nl-NL', 1),
    ('PL', 'Polacco', 'Polski', 'pl-PL', 1),
    ('RO', 'Rumeno', 'Română', 'ro-RO', 1),
    ('AR', 'Arabo', 'العربية', 'ar-SA', 1);
GO



-- ============================================================================
-- PARTE 5: POPOLAMENTO BAMBINI (100 bambini, 80% italiano)
-- ============================================================================

-- Array nomi italiani (espanso)
DECLARE @NomiItaliani TABLE (Nome NVARCHAR(100));
INSERT INTO @NomiItaliani VALUES 
    ('Alessandro'),('Sofia'),('Leonardo'),('Giulia'),('Francesco'),
    ('Aurora'),('Lorenzo'),('Alice'),('Matteo'),('Ginevra'),
    ('Gabriele'),('Emma'),('Riccardo'),('Giorgia'),('Andrea'),
    ('Martina'),('Tommaso'),('Chiara'),('Davide'),('Sara'),
    ('Federico'),('Beatrice'),('Marco'),('Elisa'),('Simone'),
    ('Francesca'),('Luca'),('Alessia'),('Giovanni'),('Valentina'),
    ('Nicola'),('Camilla'),('Antonio'),('Elena'),('Giuseppe'),
    ('Silvia'),('Michele'),('Laura'),('Pietro'),('Anna'),
    ('Stefano'),('Maria'),('Paolo'),('Federica'),('Filippo'),
    ('Roberta'),('Emanuele'),('Cristina'),('Vincenzo'),('Claudia'),
    ('Daniele'),('Serena'),('Roberto'),('Paola'),('Edoardo'),
    ('Marta'),('Giacomo'),('Valeria'),('Salvatore'),('Ilaria'),
    ('Massimo'),('Monica'),('Carlo'),('Daniela'),('Enrico'),
    ('Sabrina'),('Alberto'),('Lucia'),('Diego'),('Eleonora'),
    ('Fabio'),('Annalisa'),('Claudio'),('Carla'),('Mattia'),
    ('Rachele'),('Alessio'),('Michela'),('Manuel'),('Emanuela');

-- Array cognomi italiani
DECLARE @CognomiItaliani TABLE (Cognome NVARCHAR(100));
INSERT INTO @CognomiItaliani VALUES 
    ('Rossi'),('Russo'),('Ferrari'),('Esposito'),('Bianchi'),
    ('Romano'),('Colombo'),('Ricci'),('Marino'),('Greco'),
    ('Bruno'),('Gallo'),('Conti'),('De Luca'),('Mancini'),
    ('Costa'),('Giordano'),('Rizzo'),('Lombardi'),('Moretti'),
    ('Barbieri'),('Fontana'),('Santoro'),('Mariani'),('Rinaldi'),
    ('Caruso'),('Ferrara'),('Galli'),('Martini'),('Leone'),
    ('Longo'),('Gentile'),('Martinelli'),('Vitale'),('Lombardo'),
    ('Serra'),('Coppola'),('De Santis'),('D''Angelo'),('Marchetti'),
    ('Parisi'),('Villa'),('Conte'),('Ferraro'),('Fabbri'),
    ('Benedetti'),('Palumbo'),('Rossetti'),('Caputo'),('Bianco');

-- Nomi internazionali
DECLARE @NomiInternazionali TABLE (Nome NVARCHAR(100));
INSERT INTO @NomiInternazionali VALUES 
    ('Emma'),('Oliver'),('Charlotte'),('William'),('Sophie'),
    ('James'),('Amelia'),('Benjamin'),('Mia'),('Lucas'),
    ('Isabella'),('Henry'),('Ava'),('Alexander'),('Emily'),
    ('Michael'),('Abigail'),('Daniel'),('Harper'),('Matthew'),
    ('Marie'),('Pierre'),('Hans'),('Katrin'),('Carlos'),
    ('Ana'),('João'),('Lars'),('Piotr'),('Ion');

-- Cognomi internazionali
DECLARE @CognomiInternazionali TABLE (Cognome NVARCHAR(100));
INSERT INTO @CognomiInternazionali VALUES 
    ('Smith'),('Johnson'),('Williams'),('Brown'),('Jones'),
    ('García'),('Rodríguez'),('Martínez'),('Hernández'),('López'),
    ('Müller'),('Schmidt'),('Schneider'),('Fischer'),('Weber'),
    ('Dubois'),('Martin'),('Bernard'),('Thomas'),('Petit'),
    ('Silva'),('Santos'),('Van Dijk'),('Kowalski'),('Popescu');

-- Città italiane principali
DECLARE @CittaItaliane TABLE (Citta NVARCHAR(100), Regione NVARCHAR(100));
INSERT INTO @CittaItaliane VALUES 
    ('Roma','Lazio'),('Milano','Lombardia'),('Napoli','Campania'),
    ('Torino','Piemonte'),('Palermo','Sicilia'),('Genova','Liguria'),
    ('Bologna','Emilia-Romagna'),('Firenze','Toscana'),('Bari','Puglia'),
    ('Catania','Sicilia'),('Venezia','Veneto'),('Verona','Veneto'),
    ('Messina','Sicilia'),('Padova','Veneto'),('Trieste','Friuli-Venezia Giulia'),
    ('Brescia','Lombardia'),('Parma','Emilia-Romagna'),('Prato','Toscana'),
    ('Modena','Emilia-Romagna'),('Reggio Calabria','Calabria'),
    ('Perugia','Umbria'),('Ravenna','Emilia-Romagna'),('Livorno','Toscana'),
    ('Cagliari','Sardegna'),('Foggia','Puglia');

-- Tabella per città internazionali
DECLARE @CittaInternazionali TABLE (Citta NVARCHAR(100), Nazione NVARCHAR(100), Lingua CHAR(2));
INSERT INTO @CittaInternazionali VALUES 
    ('Londra','Regno Unito','EN'),('New York','Stati Uniti','EN'),('Toronto','Canada','EN'),
    ('Parigi','Francia','FR'),('Lione','Francia','FR'),('Marsiglia','Francia','FR'),
    ('Madrid','Spagna','ES'),('Barcellona','Spagna','ES'),('Città del Messico','Messico','ES'),
    ('Berlino','Germania','DE'),('Monaco','Germania','DE'),('Vienna','Austria','DE'),
    ('Lisbona','Portogallo','PT'),('Porto','Portogallo','PT'),('San Paolo','Brasile','PT'),
    ('Amsterdam','Paesi Bassi','NL'),('Rotterdam','Paesi Bassi','NL'),
    ('Varsavia','Polonia','PL'),('Cracovia','Polonia','PL'),
    ('Bucarest','Romania','RO'),('Cluj-Napoca','Romania','RO'),
    ('Dubai','Emirati Arabi','AR'),('Riad','Arabia Saudita','AR');

-- Generazione 100 bambini
DECLARE @Counter INT = 1;
DECLARE @Nome NVARCHAR(100);
DECLARE @Cognome NVARCHAR(100);
DECLARE @Email NVARCHAR(150);
DECLARE @DataNascita DATE;
DECLARE @Citta NVARCHAR(100);
DECLARE @Nazione NVARCHAR(100);
DECLARE @Lingua CHAR(2);
DECLARE @Punteggio INT;
DECLARE @StatoLista NVARCHAR(20);

WHILE @Counter <= 100
BEGIN
    -- 80% italiano (1-80), 20% altre lingue (81-100)
    IF @Counter <= 80
    BEGIN
        -- BAMBINI ITALIANI
        SELECT TOP 1 @Nome = Nome FROM @NomiItaliani ORDER BY NEWID();
        SELECT TOP 1 @Cognome = Cognome FROM @CognomiItaliani ORDER BY NEWID();
        SELECT TOP 1 @Citta = Citta FROM @CittaItaliane ORDER BY NEWID();
        SET @Nazione = 'Italia';
        SET @Lingua = 'IT';
    END
    ELSE
    BEGIN
        -- BAMBINI INTERNAZIONALI
        SELECT TOP 1 @Nome = Nome FROM @NomiInternazionali ORDER BY NEWID();
        SELECT TOP 1 @Cognome = Cognome FROM @CognomiInternazionali ORDER BY NEWID();
        
        -- Selezione città e lingua correlata
        SELECT TOP 1 @Citta = Citta, @Nazione = Nazione, @Lingua = Lingua 
        FROM @CittaInternazionali 
        ORDER BY NEWID();
    END
    
    -- Email generata (evita duplicati con counter)
    SET @Email = LOWER(@Nome) + '.' + LOWER(@Cognome) + CAST(@Counter AS NVARCHAR(10)) + '@famiglia.com';
    
    -- Data di nascita casuale (bambini tra 5 e 12 anni)
    SET @DataNascita = DATEADD(YEAR, -(5 + ABS(CHECKSUM(NEWID())) % 8), GETDATE());
    
    -- Punteggio comportamento: distribuzione realistica
    -- 60% buoni (65-100), 30% incerti (40-64), 10% cattivi (10-39)
    DECLARE @TipoBambino INT = ABS(CHECKSUM(NEWID())) % 100;
    IF @TipoBambino < 60
        SET @Punteggio = 65 + ABS(CHECKSUM(NEWID())) % 36; -- 65-100
    ELSE IF @TipoBambino < 90
        SET @Punteggio = 40 + ABS(CHECKSUM(NEWID())) % 25; -- 40-64
    ELSE
        SET @Punteggio = 10 + ABS(CHECKSUM(NEWID())) % 30; -- 10-39
    
    -- Stato lista basato su punteggio
    SET @StatoLista = CASE 
        WHEN @Punteggio >= 65 THEN 'Buono'
        WHEN @Punteggio >= 40 THEN 'Incerto'
        ELSE 'Cattivo'
    END;
    
    -- Inserimento bambino
    INSERT INTO Bambini (Nome, Cognome, Email, DataNascita, Citta, Nazione, CodiceLingua, 
                         PunteggioComportamento, StatoLista, UltimaValutazione)
    VALUES (@Nome, @Cognome, @Email, @DataNascita, @Citta, @Nazione, @Lingua, 
            @Punteggio, @StatoLista, DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 30, GETDATE()));
    
    SET @Counter = @Counter + 1;
END
GO

-- ============================================================================
-- PARTE 6: POPOLAMENTO LETTERINE E REGALI
-- ============================================================================

-- Liste di regali per categoria
DECLARE @RegaliGiocattoli TABLE (NomeRegalo NVARCHAR(200));
INSERT INTO @RegaliGiocattoli VALUES 
    ('LEGO Technic Ferrari'),('Barbie Dreamhouse'),('Hot Wheels Mega Garage'),
    ('Playmobil Castello dei Cavalieri'),('Monopoly Edizione Deluxe'),('UNO Flip'),
    ('Puzzle 1000 pezzi Paesaggio'),('Bambola interattiva Baby Alive'),('Robot programmabile Sphero'),
    ('Action figure Marvel Avengers'),('Casa delle bambole in legno'),('Trenino elettrico Märklin'),
    ('Macchinina telecomandata 4x4'),('Peluche gigante orso'),('Set costruzioni magnetiche'),
    ('Yo-yo professionale'),('Trottola Beyblade'),('Pista macchinine loop'),
    ('Cucina giocattolo'),('Set dottore bambini');

DECLARE @RegaliElettronici TABLE (NomeRegalo NVARCHAR(200));
INSERT INTO @RegaliElettronici VALUES 
    ('Nintendo Switch OLED'),('PlayStation 5 Digital'),('Xbox Series S'),
    ('iPad 10.2 pollici'),('Smartwatch per bambini'),('Cuffie Bluetooth Sony'),
    ('Fotocamera digitale Fujifilm'),('Tablet educativo Amazon Fire'),
    ('Console retrogaming Evercade'),('Drone DJI Mini per principianti'),
    ('Kindle Kids Edition'),('Echo Dot Kids'),('Speaker Bluetooth JBL');

DECLARE @RegaliLibri TABLE (NomeRegalo NVARCHAR(200));
INSERT INTO @RegaliLibri VALUES 
    ('Harry Potter - Collezione completa'),('Il Piccolo Principe edizione illustrata'),
    ('Enciclopedia degli animali National Geographic'),('Atlante illustrato del mondo'),
    ('Libro pop-up Il mago di Oz'),('Serie completa Geronimo Stilton'),
    ('Fumetti Marvel - Spider-Man'),('Diario di una schiappa - Serie'),
    ('Il Signore degli Anelli'),('Percy Jackson - Serie completa'),
    ('Manga One Piece'),('Atlante dello spazio');

DECLARE @RegaliSport TABLE (NomeRegalo NVARCHAR(200));
INSERT INTO @RegaliSport VALUES 
    ('Pallone da calcio Nike ufficiale'),('Bicicletta mountain bike 24"'),
    ('Monopattino elettrico Xiaomi'),('Pattini in linea Rollerblade'),
    ('Racchette da tennis Wilson'),('Canestro basket portatile'),
    ('Skateboard professionale'),('Tavola da snowboard Burton junior'),
    ('Set ping pong completo'),('Casco bici con luci LED'),
    ('Guanti da portiere Adidas'),('Scarpe calcio con tacchetti');

DECLARE @RegaliCreativi TABLE (NomeRegalo NVARCHAR(200));
INSERT INTO @RegaliCreativi VALUES 
    ('Set colori professionali Faber-Castell'),('Kit slime fai-da-te'),
    ('Tastiera musicale Yamaha 61 tasti'),('Chitarra acustica 3/4'),
    ('Set gioielli fai-da-te'),('Microscopio educativo 1200x'),
    ('Telescopio astronomico Celestron'),('Kit esperimenti scientifici'),
    ('Macchina da cucire bambini'),('Set pittura ad olio'),
    ('Kit robotica Arduino'),('Stampante 3D per bambini');

-- DICHIARAZIONE TUTTE LE VARIABILI PRIMA DEL CURSOR
DECLARE @IDBambino INT;
DECLARE @NumeroRegali INT;
DECLARE @TestoLetterina NVARCHAR(MAX);
DECLARE @LinguaBambino CHAR(2);
DECLARE @NomeBambino NVARCHAR(100);
DECLARE @IDLetterina INT;
DECLARE @RandomRegali INT;
DECLARE @i INT;
DECLARE @CategoriaRandom INT;
DECLARE @NomeRegalo NVARCHAR(200);
DECLARE @Categoria NVARCHAR(50);
DECLARE @Priorita INT;
DECLARE @TentativiRegalo INT;
DECLARE @PunteggioB INT;
DECLARE @Approvato BIT;
DECLARE @Motivo NVARCHAR(500);
DECLARE @SogliaApprovazione INT;

-- Tabella temporanea per regali usati (fuori dal cursor)
DECLARE @RegaliUsati TABLE (NomeRegalo NVARCHAR(200));

-- Cursor per popolare letterine
DECLARE cur_bambini CURSOR FOR 
    SELECT IDBambino, CodiceLingua, Nome FROM Bambini;

OPEN cur_bambini;
FETCH NEXT FROM cur_bambini INTO @IDBambino, @LinguaBambino, @NomeBambino;

WHILE @@FETCH_STATUS = 0
BEGIN
    -- Numero regali casuale (1-6, con distribuzione realistica)
    SET @RandomRegali = ABS(CHECKSUM(NEWID())) % 100;
    IF @RandomRegali < 40
        SET @NumeroRegali = 3; -- 40% richiede 3 regali
    ELSE IF @RandomRegali < 70
        SET @NumeroRegali = 2; -- 30% richiede 2 regali
    ELSE IF @RandomRegali < 85
        SET @NumeroRegali = 4; -- 15% richiede 4 regali
    ELSE IF @RandomRegali < 95
        SET @NumeroRegali = 1; -- 10% richiede 1 regalo
    ELSE
        SET @NumeroRegali = 5 + ABS(CHECKSUM(NEWID())) % 2; -- 5% richiede 5-6 regali (golosi!)
    
    -- Testo letterina personalizzato base (sarà arricchito dall'AI)
    SET @TestoLetterina = CASE @LinguaBambino
        WHEN 'IT' THEN 'Caro Babbo Natale, sono ' + @NomeBambino + ' e quest''anno sono stato molto bravo. Ho aiutato molto in casa e a scuola. Per Natale vorrei tanto ricevere alcuni regali speciali...'
        WHEN 'EN' THEN 'Dear Santa Claus, I am ' + @NomeBambino + ' and this year I have been very good. I helped a lot at home and at school. For Christmas I would love to receive some special gifts...'
        WHEN 'FR' THEN 'Cher Père Noël, je m''appelle ' + @NomeBambino + ' et cette année j''ai été très sage. J''ai beaucoup aidé à la maison et à l''école. Pour Noël j''aimerais recevoir des cadeaux spéciaux...'
        WHEN 'ES' THEN 'Querido Papá Noel, soy ' + @NomeBambino + ' y este año he sido muy bueno. He ayudado mucho en casa y en la escuela. Para Navidad me gustaría recibir algunos regalos especiales...'
        WHEN 'DE' THEN 'Lieber Weihnachtsmann, ich bin ' + @NomeBambino + ' und dieses Jahr war ich sehr brav. Ich habe viel zu Hause und in der Schule geholfen. Zu Weihnachten würde ich gerne besondere Geschenke bekommen...'
        WHEN 'PT' THEN 'Querido Papai Noel, eu sou ' + @NomeBambino + ' e este ano fui muito bem comportado. Ajudei muito em casa e na escola. Para o Natal gostaria de receber alguns presentes especiais...'
        WHEN 'NL' THEN 'Beste Kerstman, ik ben ' + @NomeBambino + ' en dit jaar ben ik heel zoet geweest. Ik heb veel geholpen thuis en op school. Met Kerstmis zou ik graag speciale cadeaus willen ontvangen...'
        WHEN 'PL' THEN 'Drogi Święty Mikołaju, jestem ' + @NomeBambino + ' i w tym roku byłem bardzo grzeczny. Dużo pomagałem w domu i w szkole. Na Boże Narodzenie chciałbym otrzymać specjalne prezenty...'
        WHEN 'RO' THEN 'Dragă Moș Crăciun, sunt ' + @NomeBambino + ' și anul acesta am fost foarte cuminte. Am ajutat mult acasă și la școală. De Crăciun aș dori să primesc cadouri speciale...'
        ELSE 'عزيزي بابا نويل، أنا ' + @NomeBambino + ' وهذا العام كنت جيداً جداً. لقد ساعدت كثيراً في المنزل والمدرسة. في عيد الميلاد أود أن أحصل على هدايا خاصة...'
    END;
    
    -- Inserimento letterina
    INSERT INTO Letterine (IDBambino, TestoRichiesta, NumeroRegaliRichiesti, DataRicezione)
    VALUES (@IDBambino, @TestoLetterina, @NumeroRegali, 
            DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 15, GETDATE()));
    
    SET @IDLetterina = SCOPE_IDENTITY();
    
    -- Reset tabella regali usati per questo bambino
    DELETE FROM @RegaliUsati;
    
    -- Inserimento regali casuali (diversificati per categoria)
    SET @i = 1;
    
    WHILE @i <= @NumeroRegali
    BEGIN
        SET @CategoriaRandom = ABS(CHECKSUM(NEWID())) % 5;
        SET @TentativiRegalo = 0;
        
        -- Loop per evitare regali duplicati nella stessa letterina
        WHILE @TentativiRegalo < 10
        BEGIN
            IF @CategoriaRandom = 0
            BEGIN
                SELECT TOP 1 @NomeRegalo = NomeRegalo FROM @RegaliGiocattoli ORDER BY NEWID();
                SET @Categoria = 'Giocattolo';
            END
            ELSE IF @CategoriaRandom = 1
            BEGIN
                SELECT TOP 1 @NomeRegalo = NomeRegalo FROM @RegaliElettronici ORDER BY NEWID();
                SET @Categoria = 'Elettronica';
            END
            ELSE IF @CategoriaRandom = 2
            BEGIN
                SELECT TOP 1 @NomeRegalo = NomeRegalo FROM @RegaliLibri ORDER BY NEWID();
                SET @Categoria = 'Libro';
            END
            ELSE IF @CategoriaRandom = 3
            BEGIN
                SELECT TOP 1 @NomeRegalo = NomeRegalo FROM @RegaliSport ORDER BY NEWID();
                SET @Categoria = 'Sport';
            END
            ELSE
            BEGIN
                SELECT TOP 1 @NomeRegalo = NomeRegalo FROM @RegaliCreativi ORDER BY NEWID();
                SET @Categoria = 'Creativo';
            END
            
            -- Verifica se regalo già usato
            IF NOT EXISTS (SELECT 1 FROM @RegaliUsati WHERE NomeRegalo = @NomeRegalo)
                BREAK;
                
            SET @TentativiRegalo = @TentativiRegalo + 1;
            SET @CategoriaRandom = (@CategoriaRandom + 1) % 5; -- Cambia categoria
        END
        
        INSERT INTO @RegaliUsati VALUES (@NomeRegalo);
        
        -- Logica approvazione basata su punteggio comportamento
        SELECT @PunteggioB = PunteggioComportamento FROM Bambini WHERE IDBambino = @IDBambino;
        
        SET @Priorita = @i;
        SET @Motivo = NULL;
        
        IF @PunteggioB >= 80
            SET @Approvato = 1; -- Bambini molto buoni: tutti i regali approvati
        ELSE IF @PunteggioB >= 65
        BEGIN
            -- Bambini buoni: 90% probabilità approvazione
            IF ABS(CHECKSUM(NEWID())) % 100 < 90
                SET @Approvato = 1;
            ELSE
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Regalo troppo costoso, ma continua così!';
            END
        END
        ELSE IF @PunteggioB >= 50
        BEGIN
            -- Bambini incerti: 70% probabilità approvazione, regali elettronici più difficili
            SET @SogliaApprovazione = CASE WHEN @Categoria = 'Elettronica' THEN 60 ELSE 70 END;
            IF ABS(CHECKSUM(NEWID())) % 100 < @SogliaApprovazione
                SET @Approvato = 1;
            ELSE
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Devi impegnarti un po'' di più quest''anno';
            END
        END
        ELSE IF @PunteggioB >= 40
        BEGIN
            -- Bambini quasi cattivi: 40% probabilità, no elettronica
            IF @Categoria = 'Elettronica'
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Questo regalo richiede un comportamento migliore';
            END
            ELSE IF ABS(CHECKSUM(NEWID())) % 100 < 40
                SET @Approvato = 1;
            ELSE
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Babbo Natale sta valutando il tuo comportamento';
            END
        END
        ELSE
        BEGIN
            -- Bambini cattivi: solo 15% probabilità, mai elettronica
            IF @Categoria = 'Elettronica'
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Il tuo comportamento non è stato buono quest''anno';
            END
            ELSE IF ABS(CHECKSUM(NEWID())) % 100 < 15
                SET @Approvato = 1;
            ELSE
            BEGIN
                SET @Approvato = 0;
                SET @Motivo = 'Devi migliorare molto il tuo comportamento';
            END
        END
        
        INSERT INTO RegaliRichiesti (IDLetterina, NomeRegalo, Categoria, Priorita, Approvato, MotivoRifiuto)
        VALUES (@IDLetterina, @NomeRegalo, @Categoria, @Priorita, @Approvato, @Motivo);
        
        SET @i = @i + 1;
    END
    
    FETCH NEXT FROM cur_bambini INTO @IDBambino, @LinguaBambino, @NomeBambino;
END

CLOSE cur_bambini;
DEALLOCATE cur_bambini;
GO

-- ============================================================================
-- PARTE 7: POPOLAMENTO COMPORTAMENTI
-- ============================================================================

-- Array comportamenti positivi (più realistici)
DECLARE @ComportamentiPositivi TABLE (Descrizione NVARCHAR(500), Punti INT);
INSERT INTO @ComportamentiPositivi VALUES 
    ('Ha aiutato la mamma a preparare la cena', 5),
    ('Ha condiviso i suoi giocattoli con il fratellino/sorellina', 8),
    ('Ha preso un ottimo voto a scuola', 10),
    ('Ha pulito la sua camera senza che glielo chiedessero', 7),
    ('Ha aiutato un compagno in difficoltà con i compiti', 12),
    ('Ha detto sempre la verità anche quando era difficile', 15),
    ('Ha portato a spasso il cane ogni giorno', 6),
    ('Ha fatto i compiti senza lamentarsi', 5),
    ('Ha mangiato tutta la verdura a pranzo', 4),
    ('Ha aiutato i nonni con la spesa pesante', 10),
    ('Ha letto un libro per intero', 8),
    ('Ha riordinato i giocattoli dopo aver giocato', 5),
    ('Ha aiutato il papà a lavare la macchina', 6),
    ('È andato a letto all''orario giusto tutta la settimana', 7),
    ('Ha fatto un disegno speciale per la maestra', 6),
    ('Ha condiviso la merenda con un amico', 5),
    ('Ha aiutato a apparecchiare la tavola', 4),
    ('Ha detto "grazie" e "per favore" sempre', 5),
    ('Ha studiato molto per un compito importante', 9),
    ('Ha consolato un amico triste', 12);

-- Array comportamenti negativi (realistici)
DECLARE @ComportamentiNegativi TABLE (Descrizione NVARCHAR(500), Punti INT);
INSERT INTO @ComportamentiNegativi VALUES 
    ('Ha litigato con il fratello/sorella', -5),
    ('Non ha ubbidito ai genitori', -8),
    ('Ha fatto i capricci al supermercato', -10),
    ('Non ha fatto i compiti di scuola', -12),
    ('Ha detto una bugia ai genitori', -15),
    ('Ha risposto male alla maestra', -18),
    ('Non ha messo in ordine i giocattoli', -4),
    ('Ha fatto dispetti al gatto/cane', -8),
    ('Si è rifiutato di mangiare a tavola', -6),
    ('Ha guardato troppa TV invece di studiare', -7),
    ('Ha rotto qualcosa per fare il monello', -10),
    ('Ha urlato in casa disturbando tutti', -6),
    ('Non ha voluto andare a letto all''orario giusto', -5),
    ('Ha preso un brutto voto per non aver studiato', -8),
    ('Ha rubato una merendina', -12),
    ('Ha spinto un compagno a scuola', -10),
    ('Ha detto una parolaccia', -7),
    ('Si è lamentato tutto il giorno', -4),
    ('Non ha ascoltato i consigli degli adulti', -6),
    ('Ha usato il tablet di nascosto', -8);

-- DICHIARAZIONE TUTTE LE VARIABILI PRIMA DEL CURSOR
DECLARE @IDBambinoComp INT;
DECLARE @PunteggioComp INT;
DECLARE @NumeroComportamenti INT;
DECLARE @j INT;
DECLARE @Tipo NVARCHAR(50);
DECLARE @Desc NVARCHAR(500);
DECLARE @Punti INT;
DECLARE @DataComp DATE;
DECLARE @SogliaPositivo INT;
DECLARE @GiorniIndietro INT;
DECLARE @ChiRegistra NVARCHAR(100);
DECLARE @RegistraRandom INT;

-- Popolamento comportamenti per ogni bambino
DECLARE cur_comp CURSOR FOR 
    SELECT IDBambino, PunteggioComportamento FROM Bambini;

OPEN cur_comp;
FETCH NEXT FROM cur_comp INTO @IDBambinoComp, @PunteggioComp;

WHILE @@FETCH_STATUS = 0
BEGIN
    -- Numero eventi proporzionale al punteggio
    -- Bambini buoni: più eventi registrati (6-12)
    -- Bambini cattivi: meno eventi (3-7)
    IF @PunteggioComp >= 65
        SET @NumeroComportamenti = 6 + ABS(CHECKSUM(NEWID())) % 7; -- 6-12
    ELSE IF @PunteggioComp >= 40
        SET @NumeroComportamenti = 4 + ABS(CHECKSUM(NEWID())) % 6; -- 4-9
    ELSE
        SET @NumeroComportamenti = 3 + ABS(CHECKSUM(NEWID())) % 5; -- 3-7
    
    SET @j = 1;
    WHILE @j <= @NumeroComportamenti
    BEGIN
        -- Distribuzione eventi basata su punteggio finale
        -- Bambini buoni: 75% positivi, 25% negativi
        -- Bambini incerti: 55% positivi, 45% negativi
        -- Bambini cattivi: 30% positivi, 70% negativi
        SET @SogliaPositivo = CASE 
            WHEN @PunteggioComp >= 65 THEN 75
            WHEN @PunteggioComp >= 40 THEN 55
            ELSE 30
        END;
        
        IF ABS(CHECKSUM(NEWID())) % 100 < @SogliaPositivo
        BEGIN
            SELECT TOP 1 @Desc = Descrizione, @Punti = Punti 
            FROM @ComportamentiPositivi ORDER BY NEWID();
            SET @Tipo = 'Positivo';
        END
        ELSE
        BEGIN
            SELECT TOP 1 @Desc = Descrizione, @Punti = Punti 
            FROM @ComportamentiNegativi ORDER BY NEWID();
            SET @Tipo = 'Negativo';
        END
        
        -- Data casuale ultimi 90 giorni (più recente = più probabile)
        SET @GiorniIndietro = CASE 
            WHEN ABS(CHECKSUM(NEWID())) % 100 < 50 THEN ABS(CHECKSUM(NEWID())) % 30  -- 50% ultimo mese
            WHEN ABS(CHECKSUM(NEWID())) % 100 < 80 THEN 30 + ABS(CHECKSUM(NEWID())) % 30  -- 30% secondo mese
            ELSE 60 + ABS(CHECKSUM(NEWID())) % 30  -- 20% terzo mese
        END;
        SET @DataComp = DATEADD(DAY, -@GiorniIndietro, GETDATE());
        
        -- Chi ha registrato il comportamento (distribuzione realistica)
        SET @RegistraRandom = ABS(CHECKSUM(NEWID())) % 100;
        IF @RegistraRandom < 40
            SET @ChiRegistra = 'Mamma';
        ELSE IF @RegistraRandom < 70
            SET @ChiRegistra = 'Papà';
        ELSE IF @RegistraRandom < 90
            SET @ChiRegistra = 'Maestra';
        ELSE
            SET @ChiRegistra = 'Nonni';
        
        INSERT INTO RegistroComportamenti (IDBambino, TipoComportamento, DescrizioneAzione, 
                                           PuntiAssegnati, DataAzione, InseritoDa)
        VALUES (@IDBambinoComp, @Tipo, @Desc, @Punti, @DataComp, @ChiRegistra);
        
        SET @j = @j + 1;
    END
    
    FETCH NEXT FROM cur_comp INTO @IDBambinoComp, @PunteggioComp;
END

CLOSE cur_comp;
DEALLOCATE cur_comp;
GO

-- ============================================================================
-- PARTE 8: VISTE UTILI
-- ============================================================================

-- Vista riepilogo completo bambini
CREATE OR ALTER VIEW vw_RiepilogoBambini AS
SELECT 
    b.IDBambino,
    b.Nome + ' ' + b.Cognome AS NomeCompleto,
    b.Email,
    DATEDIFF(YEAR, b.DataNascita, GETDATE()) AS Eta,
    b.Citta,
    b.Nazione,
    l.NomeLingua,
    l.NomeNativo AS LinguaNativa,
    l.CodiceISO639,
    b.PunteggioComportamento,
    b.StatoLista,
    b.UltimaValutazione,
    (SELECT COUNT(*) FROM Letterine WHERE IDBambino = b.IDBambino) AS NumeroLetterine,
    (SELECT COUNT(*) FROM RegistroComportamenti WHERE IDBambino = b.IDBambino AND TipoComportamento = 'Positivo') AS ComportamentiPositivi,
    (SELECT COUNT(*) FROM RegistroComportamenti WHERE IDBambino = b.IDBambino AND TipoComportamento = 'Negativo') AS ComportamentiNegativi,
    (SELECT SUM(PuntiAssegnati) FROM RegistroComportamenti WHERE IDBambino = b.IDBambino) AS TotalePunti
FROM Bambini b
INNER JOIN Lingue l ON b.CodiceLingua = l.CodiceLingua;
GO

-- Vista statistiche per lingua
CREATE OR ALTER VIEW vw_StatistichePerLingua AS
SELECT 
    l.CodiceLingua,
    l.NomeLingua,
    l.NomeNativo,
    COUNT(DISTINCT b.IDBambino) AS TotaleBambini,
    CAST(COUNT(DISTINCT b.IDBambino) * 100.0 / (SELECT COUNT(*) FROM Bambini) AS DECIMAL(5,2)) AS Percentuale,
    AVG(CAST(b.PunteggioComportamento AS FLOAT)) AS PunteggioMedio,
    SUM(CASE WHEN b.StatoLista = 'Buono' THEN 1 ELSE 0 END) AS BambiniBuoni,
    SUM(CASE WHEN b.StatoLista = 'Incerto' THEN 1 ELSE 0 END) AS BambiniIncerti,
    SUM(CASE WHEN b.StatoLista = 'Cattivo' THEN 1 ELSE 0 END) AS BambiniCattivi,
    COUNT(DISTINCT lt.IDLetterina) AS TotaleLetterine,
    SUM(lt.NumeroRegaliRichiesti) AS TotaleRegaliRichiesti
FROM Lingue l
INNER JOIN Bambini b ON l.CodiceLingua = b.CodiceLingua
LEFT JOIN Letterine lt ON b.IDBambino = lt.IDBambino
GROUP BY l.CodiceLingua, l.NomeLingua, l.NomeNativo;
GO

-- Vista dettaglio letterine con regali
CREATE OR ALTER VIEW vw_DettaglioLetterineRegali AS
SELECT 
    b.IDBambino,
    b.Nome + ' ' + b.Cognome AS NomeCompleto,
    b.Email,
    DATEDIFF(YEAR, b.DataNascita, GETDATE()) AS Eta,
    l.NomeLingua,
    b.StatoLista,
    b.PunteggioComportamento,
    lt.IDLetterina,
    lt.NumeroRegaliRichiesti,
    lt.DataRicezione,
    lt.Processata,
    lt.EmailInviata,
    rr.IDRegalo,
    rr.NomeRegalo,
    rr.Categoria,
    rr.Priorita,
    rr.Approvato,
    rr.MotivoRifiuto
FROM Bambini b
INNER JOIN Lingue l ON b.CodiceLingua = l.CodiceLingua
INNER JOIN Letterine lt ON b.IDBambino = lt.IDBambino
LEFT JOIN RegaliRichiesti rr ON lt.IDLetterina = rr.IDLetterina;
GO

