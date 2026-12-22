# Hotel Management Database Design (SQL Server)

A relational database for managing rooms, guests, reservations, services and payments.

## Features
- 7 normalized tables with primary keys, foreign keys and check constraints
- Trigger that prevents double booking
- Stored procedure for booking a room at its current rate
- View calculating room charges, service charges, payments and balance
- Analysis queries using CTEs, window functions, joins and subqueries

## Schema
- `RoomTypes` 1—* `Rooms` 1—* `Reservations` *—1 `Guests`
- `Reservations` *—* `Services` (through `ReservationServices`)
- `Reservations` 1—* `Payments`

## How to run
Open `hotel_management.sql` in SQL Server Management Studio (SQL Server 2016 SP1 or later) and execute it once.

## Test the double-booking rule
```sql
EXEC usp_BookRoom @GuestID = 3, @RoomID = 2,
     @CheckIn = '2026-12-22', @CheckOut = '2026-12-24';
-- Expected: "Room is already booked for these dates."
```

All data is fictional sample data.
