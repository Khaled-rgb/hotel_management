/* Hotel Management Database - SQL Server (2016 SP1+)
   Run once, top to bottom, in SSMS. */
CREATE DATABASE HotelDB;
GO
USE HotelDB;
GO

/* ===== 1. Tables ===== */
CREATE TABLE RoomTypes (
    RoomTypeID INT IDENTITY PRIMARY KEY,
    TypeName   NVARCHAR(50) NOT NULL UNIQUE,
    Capacity   TINYINT NOT NULL CHECK (Capacity > 0),
    BaseRate   DECIMAL(10,2) NOT NULL CHECK (BaseRate > 0)
);
CREATE TABLE Rooms (
    RoomID     INT IDENTITY PRIMARY KEY,
    RoomNumber VARCHAR(10) NOT NULL UNIQUE,
    RoomTypeID INT NOT NULL REFERENCES RoomTypes(RoomTypeID)
);
CREATE TABLE Guests (
    GuestID  INT IDENTITY PRIMARY KEY,
    FullName NVARCHAR(100) NOT NULL,
    Email    VARCHAR(100) NOT NULL UNIQUE,
    Country  NVARCHAR(50) NOT NULL
);
CREATE TABLE Reservations (
    ReservationID INT IDENTITY PRIMARY KEY,
    GuestID       INT NOT NULL REFERENCES Guests(GuestID),
    RoomID        INT NOT NULL REFERENCES Rooms(RoomID),
    CheckIn       DATE NOT NULL,
    CheckOut      DATE NOT NULL,
    NightlyRate   DECIMAL(10,2) NOT NULL CHECK (NightlyRate > 0),
    Status        VARCHAR(20) NOT NULL DEFAULT 'Confirmed'
                  CHECK (Status IN ('Confirmed','CheckedOut','Cancelled')),
    CONSTRAINT CK_Dates CHECK (CheckOut > CheckIn)
);
CREATE TABLE Services (
    ServiceID   INT IDENTITY PRIMARY KEY,
    ServiceName NVARCHAR(50) NOT NULL UNIQUE,
    Price       DECIMAL(10,2) NOT NULL CHECK (Price >= 0)
);
CREATE TABLE ReservationServices (
    ReservationID INT NOT NULL REFERENCES Reservations(ReservationID),
    ServiceID     INT NOT NULL REFERENCES Services(ServiceID),
    Quantity      INT NOT NULL CHECK (Quantity > 0),
    UnitPrice     DECIMAL(10,2) NOT NULL,
    PRIMARY KEY (ReservationID, ServiceID)
);
CREATE TABLE Payments (
    PaymentID     INT IDENTITY PRIMARY KEY,
    ReservationID INT NOT NULL REFERENCES Reservations(ReservationID),
    Amount        DECIMAL(10,2) NOT NULL CHECK (Amount > 0),
    Method        VARCHAR(20) NOT NULL CHECK (Method IN ('Cash','Card','Transfer')),
    PaidOn        DATE NOT NULL
);
CREATE INDEX IX_Reservations_Room_Dates ON Reservations(RoomID, CheckIn, CheckOut);
GO

/* ===== 2. Trigger: block double booking ===== */
CREATE TRIGGER trg_NoDoubleBooking ON Reservations
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM inserted i
        JOIN Reservations r
          ON r.RoomID = i.RoomID AND r.ReservationID <> i.ReservationID
         AND i.CheckIn < r.CheckOut AND i.CheckOut > r.CheckIn
        WHERE i.Status <> 'Cancelled' AND r.Status <> 'Cancelled')
        THROW 50001, 'Room is already booked for these dates.', 1;
END;
GO

/* ===== 3. View: invoice and balance per reservation ===== */
CREATE VIEW vw_Invoices AS
SELECT r.ReservationID, g.FullName, r.CheckIn, r.CheckOut,
       DATEDIFF(DAY, r.CheckIn, r.CheckOut) * r.NightlyRate AS RoomCharge,
       ISNULL(s.Total, 0) AS ServiceCharge,
       ISNULL(p.Total, 0) AS Paid,
       DATEDIFF(DAY, r.CheckIn, r.CheckOut) * r.NightlyRate
         + ISNULL(s.Total, 0) - ISNULL(p.Total, 0) AS Balance
FROM Reservations r
JOIN Guests g ON g.GuestID = r.GuestID
LEFT JOIN (SELECT ReservationID, SUM(Quantity * UnitPrice) AS Total
           FROM ReservationServices GROUP BY ReservationID) s
       ON s.ReservationID = r.ReservationID
LEFT JOIN (SELECT ReservationID, SUM(Amount) AS Total
           FROM Payments GROUP BY ReservationID) p
       ON p.ReservationID = r.ReservationID
WHERE r.Status <> 'Cancelled';
GO

/* ===== 4. Stored procedure: book a room ===== */
CREATE PROCEDURE usp_BookRoom
    @GuestID INT, @RoomID INT, @CheckIn DATE, @CheckOut DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Rate DECIMAL(10,2) =
        (SELECT t.BaseRate FROM Rooms rm
         JOIN RoomTypes t ON t.RoomTypeID = rm.RoomTypeID
         WHERE rm.RoomID = @RoomID);
    IF @Rate IS NULL
        THROW 50002, 'Room not found.', 1;

    INSERT INTO Reservations (GuestID, RoomID, CheckIn, CheckOut, NightlyRate)
    VALUES (@GuestID, @RoomID, @CheckIn, @CheckOut, @Rate);

    SELECT SCOPE_IDENTITY() AS NewReservationID;
END;
GO

/* ===== 5. Sample data ===== */
INSERT INTO RoomTypes (TypeName, Capacity, BaseRate)
VALUES ('Single',1,1200), ('Double',2,1800), ('Suite',4,3500);
INSERT INTO Rooms (RoomNumber, RoomTypeID)
VALUES ('101',1), ('102',2), ('103',2), ('201',3);
INSERT INTO Guests (FullName, Email, Country)
VALUES ('Sara Ali','sara@example.com','Egypt'),
       ('John Smith','john@example.com','UK'),
       ('Anna Muller','anna@example.com','Germany'),
       ('Omar Hassan','omar@example.com','Egypt');
INSERT INTO Reservations (GuestID, RoomID, CheckIn, CheckOut, NightlyRate, Status)
VALUES (1,1,'2026-10-01','2026-10-05',1200,'CheckedOut'),
       (2,4,'2026-10-10','2026-10-17',3500,'CheckedOut'),
       (3,2,'2026-11-03','2026-11-08',1800,'CheckedOut'),
       (1,3,'2026-11-20','2026-11-23',1800,'CheckedOut'),
       (4,2,'2026-12-01','2026-12-04',1800,'Cancelled'),
       (2,2,'2026-12-20','2026-12-27',1800,'Confirmed');
INSERT INTO Services (ServiceName, Price)
VALUES ('Breakfast',150), ('Airport Transfer',400), ('Spa',700);
INSERT INTO ReservationServices
VALUES (1,1,4,150), (2,2,2,400), (2,3,1,700), (3,1,5,150), (6,2,1,400);
INSERT INTO Payments (ReservationID, Amount, Method, PaidOn)
VALUES (1,5400,'Cash','2026-10-05'), (2,26000,'Card','2026-10-17'),
       (3,9750,'Card','2026-11-08'), (4,5400,'Transfer','2026-11-23'),
       (6,5000,'Card','2026-12-20');
GO

/* ===== 6. Analysis queries ===== */
-- Q1: Monthly room revenue (by check-in month) with running total
WITH Monthly AS (
    SELECT FORMAT(CheckIn,'yyyy-MM') AS Mth,
           SUM(DATEDIFF(DAY,CheckIn,CheckOut) * NightlyRate) AS Revenue
    FROM Reservations WHERE Status <> 'Cancelled'
    GROUP BY FORMAT(CheckIn,'yyyy-MM'))
SELECT Mth, Revenue, SUM(Revenue) OVER (ORDER BY Mth) AS RunningTotal
FROM Monthly ORDER BY Mth;

-- Q2: Room types ranked by revenue
SELECT t.TypeName,
       SUM(DATEDIFF(DAY,r.CheckIn,r.CheckOut) * r.NightlyRate) AS Revenue,
       RANK() OVER (ORDER BY SUM(DATEDIFF(DAY,r.CheckIn,r.CheckOut)
                    * r.NightlyRate) DESC) AS RevenueRank
FROM Reservations r
JOIN Rooms rm ON rm.RoomID = r.RoomID
JOIN RoomTypes t ON t.RoomTypeID = rm.RoomTypeID
WHERE r.Status <> 'Cancelled'
GROUP BY t.TypeName;

-- Q3: Rooms free in a date range
DECLARE @From DATE = '2026-12-22', @To DATE = '2026-12-25';
SELECT rm.RoomNumber FROM Rooms rm
WHERE NOT EXISTS (SELECT 1 FROM Reservations r
    WHERE r.RoomID = rm.RoomID AND r.Status <> 'Cancelled'
      AND r.CheckIn < @To AND r.CheckOut > @From);

-- Q4: Repeat guests
SELECT g.FullName, COUNT(*) AS Stays
FROM Guests g JOIN Reservations r ON r.GuestID = g.GuestID
WHERE r.Status <> 'Cancelled'
GROUP BY g.GuestID, g.FullName HAVING COUNT(*) > 1;

-- Q5: Unpaid balances
SELECT * FROM vw_Invoices WHERE Balance > 0 ORDER BY Balance DESC;
