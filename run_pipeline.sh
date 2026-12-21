echo "Downloading ROMs..."
./scripts/download_roms.sh
echo "Done downloading all ROMs"

echo
echo
echo

echo "Decompressing ROMs..."
./scripts/untar_roms.sh
echo "Done decompressing ROMs"

echo
echo
echo

echo "Unpacking images..."
./scripts/unpack_images.sh
echo "Done unpacking images"

echo
echo
echo

echo "Extracting DTS files..."
./scripts/extract_dts.sh
echo "Done extracting DTS files"

echo
echo
echo

echo "Dumping vendor pairs..."
./scripts/dump_vendor_pairs.sh
echo "Done dumping vendor pairs"

echo "Extracting some useful data..."
./scripts/filter_platform_dts.sh
echo "Done extracting useful data"

echo
echo
echo

echo "Done running."
