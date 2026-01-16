all:
	odin build . -out:vu_meter.exe -o:speed

clean:
	rm -f ./vu_meter.exe

run:
	./vu_meter.exe
