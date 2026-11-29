import Base

type Booking is Data:
  SoldOut{}
  Booked{remaining: Nat}

def book(seats: Nat) -> Booking:
  match seats:
    case 0n: SoldOut{}
    case 1n+left: Booked{left}

law booking_takes_one_seat:
  for left: Nat
  {book(1n+left) == Booked{left} : Booking}

def booking_takes_one_seat(left):
  {==}
